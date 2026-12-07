/**
 * Reads the org's Salesforce limits for the Salesforce Limits tab and its alerts: org limits (storage, API requests,
 * async Apex, emails, platform events and the rest), user and permission set licenses, Apex code size, static
 * resources, scheduled Apex jobs and public file links.
 *
 * Every query runs in user mode, so people see only what their own access allows. A part they can't read (for
 * example licenses without "View Setup and Configuration") is left out and named in Overview.notes; the rest still
 * shows. Nothing is written and nothing leaves the org.
 */
public with sharing class LimitsService {
  /** Salesforce allows 6,000,000 characters of Apex by default (comments, tests and managed packages don't count). */
  public static final Long APEX_CODE_LIMIT = 6000000;
  /** Up to 100 scheduled Apex jobs at a time. */
  public static final Long SCHEDULED_JOB_LIMIT = 100;
  /** Static resources: 250 MB per org. */
  public static final Long STATIC_RESOURCE_LIMIT = 250L * 1048576L;

  /** Org limits shown first, in this order: key -> [label, what uses it, unit]. Every other org limit goes in "more". */
  @TestVisible
  private static final Map<String, List<String>> MAIN = new Map<String, List<String>>{
    'DataStorageMB' => new List<String>{
      'Data storage',
      'Records of every object',
      'MB'
    },
    'FileStorageMB' => new List<String>{
      'File storage',
      'Files, attachments and documents',
      'MB'
    },
    'DailyApiRequests' => new List<String>{
      'API requests (24 h)',
      'Integrations, data loaders, the Salesforce CLI and other tools',
      ''
    },
    'DailyAsyncApexExecutions' => new List<String>{
      'Async Apex (24 h)',
      'Batch Apex, queueables, future methods and scheduled jobs',
      ''
    },
    'HourlyPublishedPlatformEvents' => new List<String>{
      'Platform events (hour)',
      'Events published by flows, Apex and integrations',
      ''
    },
    'SingleEmail' => new List<String>{
      'Single emails (today)',
      'Emails sent by Apex, flows and the API to outside addresses',
      ''
    },
    'MassEmail' => new List<String>{
      'Mass emails (today)',
      'List emails and mass emails',
      ''
    },
    'DailyWorkflowEmails' => new List<String>{
      'Workflow emails (24 h)',
      'Email alerts from flows and workflow rules',
      ''
    },
    'DailyBulkApiBatches' => new List<String>{
      'Bulk API batches (24 h)',
      'Data loads through the Bulk API',
      ''
    },
    'DailyBulkV2QueryJobs' => new List<String>{
      'Bulk API 2.0 query jobs (24 h)',
      'Large data exports',
      ''
    },
    'ContentDistViewLimit' => new List<String>{
      'File link views (24 h)',
      'Opens of public file links (Content Delivery)',
      ''
    },
    'ContentDistBandwidthLimitMB' => new List<String>{
      'File link bandwidth (24 h)',
      'Data downloaded through public file links',
      'MB'
    },
    'ContentPublicationLimit' => new List<String>{
      'File publishing (24 h)',
      'Files and new versions uploaded',
      ''
    },
    'PermissionSets' => new List<String>{
      'Permission sets',
      'Custom permission sets in the org',
      ''
    }
  };

  public class Item {
    @AuraEnabled
    public String key;
    @AuraEnabled
    public String label;
    @AuraEnabled
    public String usedBy;
    @AuraEnabled
    public String unit;
    @AuraEnabled
    public Long used;
    /** Null when there is no limit (a count only). */
    @AuraEnabled
    public Long max;
    /** Percent used, 0-100+ (null when there is no limit). */
    @AuraEnabled
    public Integer percent;
  }

  public class FileLink {
    @AuraEnabled
    public String name;
    @AuraEnabled
    public Long views;
    @AuraEnabled
    public Datetime lastViewed;
    @AuraEnabled
    public Datetime expires;
  }

  public class Overview {
    /** Storage and the daily limits most orgs watch. */
    @AuraEnabled
    public List<Item> main = new List<Item>();
    /** Every other org limit, sorted by name. */
    @AuraEnabled
    public List<Item> more = new List<Item>();
    /** Apex code size, static resources, scheduled Apex jobs. */
    @AuraEnabled
    public List<Item> code = new List<Item>();
    @AuraEnabled
    public List<Item> licenses = new List<Item>();
    @AuraEnabled
    public List<Item> permLicenses = new List<Item>();
    /** Public file links: how many and how often they were opened. */
    @AuraEnabled
    public List<Item> fileLinks = new List<Item>();
    @AuraEnabled
    public List<FileLink> topLinks = new List<FileLink>();
    /** Parts left out because this user can't read them. */
    @AuraEnabled
    public List<String> notes = new List<String>();
    @AuraEnabled
    public String orgName = UserInfo.getOrganizationName();
    @AuraEnabled
    public Datetime asOf = System.now();
  }

  /** Every limit this user can read. */
  public static Overview overview() {
    Overview o = new Overview();
    Map<String, System.OrgLimit> all = new Map<String, System.OrgLimit>(
      OrgLimits.getMap()
    );
    for (String key : MAIN.keySet()) {
      System.OrgLimit l = all.remove(key);
      if (l != null) {
        List<String> m = MAIN.get(key);
        o.main.add(item(key, m[0], m[1], m[2], l.getValue(), l.getLimit()));
      }
    }
    List<String> rest = new List<String>(all.keySet());
    rest.sort();
    for (String key : rest) {
      System.OrgLimit l = all.get(key);
      if (l.getLimit() > 0) {
        o.more.add(
          item(
            key,
            readable(key),
            null,
            key.endsWith('MB') ? 'MB' : '',
            l.getValue(),
            l.getLimit()
          )
        );
      }
    }
    try {
      o.code.add(
        item(
          'ApexCode',
          'Apex code size',
          apexCodeNote(),
          'chars',
          apexCodeSize(),
          APEX_CODE_LIMIT
        )
      );
    } catch (Exception e) {
      o.notes.add('Apex code size: ' + reason(e));
    }
    try {
      o.code.add(
        item(
          'StaticResources',
          'Static resources',
          staticResourceNote(),
          'bytes',
          staticResourceSize(),
          STATIC_RESOURCE_LIMIT
        )
      );
    } catch (Exception e) {
      o.notes.add('Static resources: ' + reason(e));
    }
    try {
      o.code.add(
        item(
          'ScheduledJobs',
          'Scheduled Apex jobs',
          'Jobs waiting to run',
          '',
          scheduledJobs(),
          SCHEDULED_JOB_LIMIT
        )
      );
    } catch (Exception e) {
      o.notes.add('Scheduled Apex jobs: ' + reason(e));
    }
    try {
      addLicenses(o);
    } catch (Exception e) {
      o.notes.add('Licenses: ' + reason(e));
    }
    try {
      addFileLinks(o);
    } catch (Exception e) {
      o.notes.add('Public file links: ' + reason(e));
    }
    return o;
  }

  /** The limits that count for alerts (org limits and code; licenses never alert), fullest first. */
  public static List<Item> alertable(Overview o) {
    List<Item> out = new List<Item>();
    out.addAll(o.main);
    out.addAll(o.more);
    out.addAll(o.code);
    return out;
  }

  private static String reason(Exception e) {
    return e instanceof System.QueryException ||
      e instanceof System.NoAccessException
      ? 'you need "View Setup and Configuration" to see this.'
      : 'could not be read (' + e.getMessage().left(120) + ').';
  }

  /** Licenses the org owns (seats > 0); the ones in use first. */
  private static void addLicenses(Overview o) {
    List<Item> used = new List<Item>();
    List<Item> unused = new List<Item>();
    for (UserLicense l : [
      SELECT Name, Status, TotalLicenses, UsedLicenses
      FROM UserLicense
      WHERE TotalLicenses > 0
      WITH USER_MODE
      ORDER BY Name
      LIMIT 200
    ]) {
      Item i = item(
        'UL:' + l.Name,
        l.Name,
        l.Status == 'Active' ? null : l.Status,
        '',
        l.UsedLicenses,
        l.TotalLicenses
      );
      (l.UsedLicenses > 0 ? used : unused).add(i);
    }
    o.licenses.addAll(used);
    o.licenses.addAll(unused);
    used = new List<Item>();
    unused = new List<Item>();
    for (PermissionSetLicense l : [
      SELECT MasterLabel, TotalLicenses, UsedLicenses, ExpirationDate
      FROM PermissionSetLicense
      WHERE TotalLicenses > 0
      WITH USER_MODE
      ORDER BY MasterLabel
      LIMIT 500
    ]) {
      Item i = item(
        'PSL:' + l.MasterLabel,
        l.MasterLabel,
        l.ExpirationDate == null ? null : 'Ends ' + l.ExpirationDate.format(),
        '',
        l.UsedLicenses,
        l.TotalLicenses
      );
      (l.UsedLicenses > 0 ? used : unused).add(i);
    }
    o.permLicenses.addAll(used);
    o.permLicenses.addAll(unused);
  }

  /** Public file links (ContentDistribution) this user can see: count, opens and the most opened ones. */
  private static void addFileLinks(Overview o) {
    Integer total = 0;
    Long views = 0;
    for (AggregateResult r : [
      SELECT COUNT(Id) n, SUM(ViewCount) v
      FROM ContentDistribution
      WITH USER_MODE
    ]) {
      total = (Integer) r.get('n');
      Object v = r.get('v');
      views = v == null ? 0 : ((Decimal) v).longValue();
    }
    Datetime now = System.now();
    Integer active = [
      SELECT COUNT()
      FROM ContentDistribution
      WHERE PreferencesExpires = FALSE OR ExpiryDate > :now
      WITH USER_MODE
    ];
    o.fileLinks.add(
      item('FileLinks', 'Public file links', active + ' active now', '', total, null)
    );
    o.fileLinks.add(
      item(
        'FileLinkViews',
        'Opens of all links (all time)',
        'Every view of every link',
        '',
        views,
        null
      )
    );
    for (ContentDistribution d : [
      SELECT Name, ViewCount, LastViewDate, ExpiryDate, PreferencesExpires
      FROM ContentDistribution
      WITH USER_MODE
      ORDER BY ViewCount DESC NULLS LAST, CreatedDate DESC
      LIMIT 10
    ]) {
      FileLink l = new FileLink();
      l.name = d.Name;
      l.views = d.ViewCount == null ? 0 : d.ViewCount;
      l.lastViewed = d.LastViewDate;
      l.expires = d.PreferencesExpires == true ? d.ExpiryDate : null;
      o.topLinks.add(l);
    }
  }

  private static Long staticResourceSize() {
    List<AggregateResult> rows = [
      SELECT SUM(BodyLength) b
      FROM StaticResource
      WHERE NamespacePrefix = NULL
      WITH USER_MODE
    ];
    Object b = rows.isEmpty() ? null : rows.get(0).get('b');
    return b == null ? 0 : ((Decimal) b).longValue();
  }

  private static String staticResourceNote() {
    Integer n = [
      SELECT COUNT()
      FROM StaticResource
      WHERE NamespacePrefix = NULL
      WITH USER_MODE
    ];
    return n + ' files (250 MB per org; managed packages not counted)';
  }

  /** Characters of Apex the platform counts: classes and triggers without comments; test classes left out by name. */
  @TestVisible
  private static Long apexCodeSize() {
    Long total = 0;
    for (ApexClass c : [
      SELECT Name, LengthWithoutComments
      FROM ApexClass
      WHERE NamespacePrefix = NULL
      WITH USER_MODE
      LIMIT 10000
    ]) {
      if (!isTestName(c.Name) && c.LengthWithoutComments != null) {
        total += c.LengthWithoutComments;
      }
    }
    for (ApexTrigger t : [
      SELECT LengthWithoutComments
      FROM ApexTrigger
      WHERE NamespacePrefix = NULL
      WITH USER_MODE
      LIMIT 10000
    ]) {
      total += t.LengthWithoutComments == null ? 0 : t.LengthWithoutComments;
    }
    return total;
  }

  private static String apexCodeNote() {
    Integer classes = [
      SELECT COUNT()
      FROM ApexClass
      WHERE NamespacePrefix = NULL
      WITH USER_MODE
    ];
    Integer triggers = [
      SELECT COUNT()
      FROM ApexTrigger
      WHERE NamespacePrefix = NULL
      WITH USER_MODE
    ];
    return classes +
      ' classes and ' +
      triggers +
      ' triggers (comments and test classes not counted; Setup shows the exact figure)';
  }

  /** Salesforce can't be asked which classes are @isTest: classes named …Test, …Tests or Test… are left out. */
  @TestVisible
  private static Boolean isTestName(String name) {
    return name != null &&
      (name.endsWith('Test') ||
      name.endsWith('Tests') ||
      name.startsWith('Test'));
  }

  private static Integer scheduledJobs() {
    return [
      SELECT COUNT()
      FROM CronTrigger
      WHERE
        CronJobDetail.JobType = '7'
        AND State NOT IN ('COMPLETE', 'DELETED', 'ERROR')
      WITH USER_MODE
    ];
  }

  /** "DailyBulkV2QueryJobs" -> "Daily Bulk V2 Query Jobs". */
  @TestVisible
  private static String readable(String key) {
    return key.replaceAll('([a-z0-9])([A-Z])', '$1 $2')
      .replaceAll('([A-Z]+)([A-Z][a-z])', '$1 $2');
  }

  @TestVisible
  private static Item item(
    String key,
    String label,
    String usedBy,
    String unit,
    Long used,
    Long max
  ) {
    Item i = new Item();
    i.key = key;
    i.label = label;
    i.usedBy = usedBy;
    i.unit = unit;
    i.used = used == null ? 0 : used;
    i.max = max;
    i.percent = max == null || max <= 0
      ? null
      : (Integer) Math.floor((Decimal) i.used * 100 / max);
    return i;
  }
}
