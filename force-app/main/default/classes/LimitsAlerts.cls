/**
 * Hourly limit alerts: when an org limit reaches the chosen level, the people picked in the Salesforce Limits tab
 * get an email. At most one email a day, plus another the same day only when more limits cross the level.
 * Licenses never alert.
 *
 * The emails go to internal users by user Id (setTargetObjectId), so they don't use the org's daily single-email
 * limit. The job runs as the person who turned the alerts on, with their access.
 */
public with sharing class LimitsAlerts implements Schedulable {
  public static final String JOB_NAME = 'Salesforce Limits alerts';
  /** Every hour, at minute 15. */
  public static final String CRON = '0 15 * * * ?';
  public static final Integer DEFAULT_LEVEL = 90;
  public static final Integer MAX_RECIPIENTS = 10;
  /** The custom permission (in the Salesforce Limits Manager permission set) needed to change the alerts. */
  public static final String MANAGE = 'Manage_Limit_Alerts';

  /** Why the last send failed (for the tab's test button). */
  public static String lastError;

  /** Tests: a made-up overview (limits over the level), and the send result without sending. */
  @TestVisible
  private static LimitsService.Overview testOverview;
  @TestVisible
  private static Boolean testSendResult;
  @TestVisible
  private static List<Messaging.SingleEmailMessage> testSent = new List<Messaging.SingleEmailMessage>();

  public class LimitsAlertsException extends Exception {
  }

  public void execute(SchedulableContext sc) {
    check(System.today());
  }

  /** Checks the limits and emails when due. Returns how many limits were in the email (0 = none sent). */
  public static Integer check(Date today) {
    Limits_Alert_Setting__c s = settings();
    if (s.Enabled__c != true) {
      return 0;
    }
    // the job runs as the manager who turned the alerts on: if they lost the right to manage them, it stops here
    if (!canChange()) {
      return 0;
    }
    List<Id> to = recipientIds(s.Recipients__c);
    if (to.isEmpty()) {
      return 0;
    }
    Integer level = levelOf(s);
    List<LimitsService.Item> over = over(read(), level);
    if (!due(s, today, over.size())) {
      return 0;
    }
    if (!send(messages(to, over, level, false))) {
      return 0;
    }
    s.Last_Sent_On__c = today;
    s.Last_Count__c = over.size();
    save(s);
    return over.size();
  }

  /** The limits now. */
  public static LimitsService.Overview read() {
    return testOverview != null ? testOverview : LimitsService.overview();
  }

  /**
   * This user may change the alerts: the Manage Limit Alerts custom permission and access to the alert setting
   * (both in the Salesforce Limits Manager permission set). Checked before every write of the setting.
   */
  public static Boolean canChange() {
    return FeatureManagement.checkPermission(MANAGE) &&
      Limits_Alert_Setting__c.SObjectType.getDescribe(SObjectDescribeOptions.DEFERRED)
        .isAccessible();
  }

  /**
   * Saves the package's own PROTECTED custom setting. System mode on purpose: subscriber users can't create or edit a
   * custom setting without "Customize Application", and this record is the package's internal configuration, not
   * customer data. Callers check canChange() first (LimitsController.saveAlertSettings, check()).
   */
  public static void save(Limits_Alert_Setting__c s) {
    if (!canChange()) {
      throw new LimitsAlertsException('Not allowed to change the Salesforce Limits alerts.');
    }
    upsert as system s;
  }

  /** The org-wide alert settings (a new, unsaved one when there are none yet). */
  public static Limits_Alert_Setting__c settings() {
    Limits_Alert_Setting__c s = Limits_Alert_Setting__c.getOrgDefaults();
    return s == null ? new Limits_Alert_Setting__c() : s;
  }

  public static Integer levelOf(Limits_Alert_Setting__c s) {
    return s.Level__c == null ? DEFAULT_LEVEL : s.Level__c.intValue();
  }

  /** Org limits and code limits at or over the level, fullest first. */
  public static List<LimitsService.Item> over(
    LimitsService.Overview o,
    Integer level
  ) {
    List<Fullest> found = new List<Fullest>();
    for (LimitsService.Item i : LimitsService.alertable(o)) {
      if (i.percent != null && i.percent >= level) {
        found.add(new Fullest(i));
      }
    }
    found.sort();
    List<LimitsService.Item> out = new List<LimitsService.Item>();
    for (Fullest f : found) {
      out.add(f.item);
    }
    return out;
  }

  /** Something is over the level, and either nothing was sent today or more limits are over than at the last email. */
  public static Boolean due(
    Limits_Alert_Setting__c s,
    Date today,
    Integer overCount
  ) {
    if (overCount == 0) {
      return false;
    }
    if (s.Last_Sent_On__c != today) {
      return true;
    }
    return overCount >
      (s.Last_Count__c == null ? 0 : s.Last_Count__c.intValue());
  }

  /** "005…,005…" -> valid user Ids (bad parts dropped, at most MAX_RECIPIENTS). */
  public static List<Id> recipientIds(String stored) {
    List<Id> out = new List<Id>();
    if (String.isBlank(stored)) {
      return out;
    }
    for (String part : stored.split(',')) {
      String p = part.trim();
      if (
        (p.length() == 15 || p.length() == 18) &&
        p.startsWith('005') &&
        p.isAlphanumeric() &&
        out.size() < MAX_RECIPIENTS
      ) {
        Id i = (Id) p;
        if (!out.contains(i)) {
          out.add(i);
        }
      }
    }
    return out;
  }

  /** One email per person; test = true marks it as a test. */
  public static List<Messaging.SingleEmailMessage> messages(
    List<Id> to,
    List<LimitsService.Item> over,
    Integer level,
    Boolean test
  ) {
    String org = UserInfo.getOrganizationName();
    String subject =
      (test ? '[Test] ' : '') +
      'Salesforce Limits: ' +
      (over.isEmpty()
        ? 'no limit is at ' + level + '% or more'
        : over.size() +
          (over.size() == 1 ? ' limit is' : ' limits are') +
          ' at ' +
          level +
          '% or more') +
      ' in ' +
      org;
    String link = tabUrl();
    String text =
      (test
        ? 'This is a test of the Salesforce Limits alerts.\n\n'
        : '') +
      (over.isEmpty()
        ? 'No limit in ' + org + ' is at ' + level + '% or more right now.\n'
        : 'These limits in ' + org + ' are at ' + level + '% or more:\n');
    String html =
      '<p>' +
      (test
        ? 'This is a test of the Salesforce Limits alerts.</p><p>'
        : '') +
      (over.isEmpty()
        ? 'No limit in <b>' +
          org.escapeHtml4() +
          '</b> is at ' +
          level +
          '% or more right now.</p>'
        : 'These limits in <b>' +
          org.escapeHtml4() +
          '</b> are at ' +
          level +
          '% or more:</p><table cellpadding="4" style="border-collapse:collapse">');
    for (LimitsService.Item i : over) {
      String line = i.percent + '%  ' + i.label + ': ' + i.used + ' of ' + i.max;
      text += '- ' + line + (String.isBlank(i.unit) ? '' : ' ' + i.unit) + '\n';
      html +=
        '<tr><td style="font-weight:bold;color:' +
        (i.percent >= 95 ? '#ba0517' : '#a96404') +
        '">' +
        i.percent +
        '%</td><td>' +
        i.label.escapeHtml4() +
        '</td><td>' +
        i.used +
        ' of ' +
        i.max +
        (String.isBlank(i.unit) ? '' : ' ' + i.unit.escapeHtml4()) +
        '</td></tr>';
    }
    if (!over.isEmpty()) {
      html += '</table>';
    }
    text += '\nSee every limit: ' + link + '\n';
    html +=
      '<p><a href="' +
      link.escapeHtml4() +
      '">Open Salesforce Limits</a></p>' +
      '<p style="color:#706e6b;font-size:12px">You get this because you were picked for limit alerts in the ' +
      'Salesforce Limits tab. At most one email a day, unless more limits cross the level.</p>';
    List<Messaging.SingleEmailMessage> out = new List<Messaging.SingleEmailMessage>();
    for (Id userId : to) {
      Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
      m.setTargetObjectId(userId);
      m.setSaveAsActivity(false);
      m.setSubject(subject);
      m.setPlainTextBody(text);
      m.setHtmlBody(html);
      out.add(m);
    }
    return out;
  }

  /** Sends; false when the org can't send email now (deliverability off, or a send failed). */
  public static Boolean send(List<Messaging.SingleEmailMessage> msgs) {
    if (msgs.isEmpty()) {
      return false;
    }
    if (testSendResult != null) {
      testSent.addAll(msgs);
      return testSendResult;
    }
    try {
      Boolean ok = true;
      for (Messaging.SendEmailResult r : Messaging.sendEmail(msgs, false)) {
        ok = ok && r.isSuccess();
      }
      return ok;
    } catch (Exception e) {
      lastError = e.getMessage();
      return false;
    }
  }

  /** The Salesforce Limits tab in this org (namespace prefix included when installed as a package). */
  public static String tabUrl() {
    String cls = String.valueOf(LimitsAlerts.class);
    String ns = cls.contains('.') ? cls.substringBefore('.') + '__' : '';
    return URL.getOrgDomainUrl().toExternalForm() +
      '/lightning/n/' +
      ns +
      'Salesforce_Limits';
  }

  // ---------- the hourly job ----------

  public static Boolean isScheduled() {
    return jobId() != null;
  }

  public static Id jobId() {
    for (CronTrigger t : [
      SELECT Id
      FROM CronTrigger
      WHERE CronJobDetail.Name = :JOB_NAME
      WITH USER_MODE
      LIMIT 1
    ]) {
      return t.Id;
    }
    return null;
  }

  /** Starts the hourly job (once). */
  public static void schedule() {
    if (!isScheduled()) {
      System.schedule(JOB_NAME, CRON, new LimitsAlerts());
    }
  }

  public static void unschedule() {
    Id i = jobId();
    if (i != null) {
      try {
        System.abortJob(i);
      } catch (Exception e) {
        throw new LimitsAlertsException(
          'The hourly check was started by someone else and could not be stopped. Ask an admin to delete "' +
          JOB_NAME +
          '" in Setup → Scheduled Jobs.'
        );
      }
    }
  }

  private class Fullest implements Comparable {
    LimitsService.Item item;
    Fullest(LimitsService.Item item) {
      this.item = item;
    }
    public Integer compareTo(Object other) {
      return ((Fullest) other).item.percent - item.percent;
    }
  }
}
