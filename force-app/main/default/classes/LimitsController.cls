/**
 * The Salesforce Limits tab. Anyone with the "Salesforce Limits Viewer" permission set sees the limits; only people
 * with the "Manage Limit Alerts" custom permission (in "Salesforce Limits Manager") can change the alerts.
 */
public with sharing class LimitsController {
  public static final String MANAGE = LimitsAlerts.MANAGE;
  /** Longest people search text. */
  public static final Integer MAX_TERM = 80;

  public class Person {
    @AuraEnabled
    public Id id;
    @AuraEnabled
    public String name;
    @AuraEnabled
    public String email;
  }

  public class AlertSettings {
    @AuraEnabled
    public Boolean canManage = false;
    @AuraEnabled
    public Boolean enabled = false;
    @AuraEnabled
    public Integer level = LimitsAlerts.DEFAULT_LEVEL;
    @AuraEnabled
    public List<Person> recipients = new List<Person>();
    @AuraEnabled
    public Boolean scheduled = false;
    @AuraEnabled
    public Date lastSentOn;
    @AuraEnabled
    public Integer maxRecipients = LimitsAlerts.MAX_RECIPIENTS;
  }

  @AuraEnabled
  public static LimitsService.Overview getOverview() {
    try {
      return LimitsService.overview();
    } catch (Exception e) {
      throw aura(e);
    }
  }

  @AuraEnabled
  public static AlertSettings getAlertSettings() {
    try {
      return current();
    } catch (Exception e) {
      throw aura(e);
    }
  }

  /** Saves the alerts and starts or stops the hourly job. */
  @AuraEnabled
  public static AlertSettings saveAlertSettings(
    Boolean enabled,
    Integer level,
    List<Id> recipientIds
  ) {
    requireManage();
    if (level == null || level < 50 || level > 99) {
      throw message('Choose a level between 50% and 99%.');
    }
    // each Id once, and the count checked before anything is read
    List<Id> unique = new List<Id>();
    for (Id i : recipientIds == null ? new List<Id>() : recipientIds) {
      if (i != null && !unique.contains(i)) {
        unique.add(i);
      }
      if (unique.size() > LimitsAlerts.MAX_RECIPIENTS) {
        throw message(
          'Pick at most ' + LimitsAlerts.MAX_RECIPIENTS + ' people.'
        );
      }
    }
    List<Person> people = people(unique);
    if (enabled == true && people.isEmpty()) {
      throw message('Pick at least one person to email.');
    }
    try {
      Limits_Alert_Setting__c s = LimitsAlerts.settings();
      s.Enabled__c = enabled == true;
      s.Level__c = level;
      List<String> ids = new List<String>();
      for (Person p : people) {
        ids.add(p.id);
      }
      s.Recipients__c = String.join(ids, ',');
      LimitsAlerts.save(s); // checks Manage Limit Alerts again before writing
      if (s.Enabled__c) {
        LimitsAlerts.schedule();
      } else {
        LimitsAlerts.unschedule();
      }
      return current();
    } catch (Exception e) {
      throw aura(e);
    }
  }

  /** Active internal users whose name or email starts with the words typed (at least 2 letters). */
  @AuraEnabled
  public static List<Person> findPeople(String term) {
    requireManage();
    String t = term == null ? '' : term.normalizeSpace().left(MAX_TERM);
    List<Person> out = new List<Person>();
    if (t.length() < 2) {
      return out;
    }
    // bind variables: no injection; % and _ typed by the person are matched as themselves
    String starts = t.replace('\\', '\\\\').replace('%', '\\%').replace('_', '\\_') + '%';
    String anyWord = '% ' + starts;
    try {
      for (User u : [
        SELECT Id, Name, Email
        FROM User
        WHERE
          IsActive = TRUE
          AND UserType = 'Standard'
          AND (Name LIKE :starts
          OR Name LIKE :anyWord
          OR Email LIKE :starts)
        WITH USER_MODE
        ORDER BY Name
        LIMIT 20
      ]) {
        out.add(person(u));
      }
      return out;
    } catch (Exception e) {
      throw aura(e);
    }
  }

  /** Sends a test email now to the saved people, with whatever is over the level now. Returns how many got it. */
  @AuraEnabled
  public static Integer sendTestAlert() {
    requireManage();
    Limits_Alert_Setting__c s = LimitsAlerts.settings();
    List<Id> to = LimitsAlerts.recipientIds(s.Recipients__c);
    if (to.isEmpty()) {
      throw message('Save at least one person first.');
    }
    Integer level = LimitsAlerts.levelOf(s);
    List<LimitsService.Item> over;
    try {
      over = LimitsAlerts.over(LimitsAlerts.read(), level);
    } catch (Exception e) {
      throw aura(e);
    }
    if (!LimitsAlerts.send(LimitsAlerts.messages(to, over, level, true))) {
      throw message(
        'The email was not sent. Check Setup → Deliverability (Access level: All email). ' +
        (LimitsAlerts.lastError == null ? '' : LimitsAlerts.lastError)
      );
    }
    return to.size();
  }

  private static AlertSettings current() {
    AlertSettings a = new AlertSettings();
    a.canManage = canManage();
    Limits_Alert_Setting__c s = LimitsAlerts.settings();
    a.enabled = s.Enabled__c == true;
    a.level = LimitsAlerts.levelOf(s);
    a.lastSentOn = s.Last_Sent_On__c;
    a.recipients = people(LimitsAlerts.recipientIds(s.Recipients__c));
    a.scheduled = LimitsAlerts.isScheduled();
    return a;
  }

  /** The users behind the Ids, in the same order; inactive or unknown ones dropped. */
  private static List<Person> people(List<Id> ids) {
    List<Person> out = new List<Person>();
    if (ids == null || ids.isEmpty()) {
      return out;
    }
    Map<Id, User> byId = new Map<Id, User>(
      [
        SELECT Id, Name, Email
        FROM User
        WHERE Id IN :ids AND IsActive = TRUE AND UserType = 'Standard'
        WITH USER_MODE
      ]
    );
    for (Id i : ids) {
      if (byId.containsKey(i)) {
        out.add(person(byId.remove(i)));
      }
    }
    return out;
  }

  private static Person person(User u) {
    Person p = new Person();
    p.id = u.Id;
    p.name = u.Name;
    p.email = u.Email;
    return p;
  }

  /** The Manage Limit Alerts custom permission and access to the alert setting. */
  public static Boolean canManage() {
    return LimitsAlerts.canChange();
  }

  private static void requireManage() {
    if (!canManage()) {
      throw message(
        'Only people with the "Salesforce Limits Manager" permission set can change the alerts.'
      );
    }
  }

  private static AuraHandledException message(String text) {
    AuraHandledException e = new AuraHandledException(text);
    e.setMessage(text);
    return e;
  }

  private static AuraHandledException aura(Exception e) {
    if (e instanceof AuraHandledException) {
      return (AuraHandledException) e;
    }
    return message(e.getMessage());
  }
}
