@IsTest
private class LimitsAlertsTest {
  /** A made-up org: API requests at 96 %, data storage at 91 %, file storage at 40 %, a license full. */
  private static LimitsService.Overview busyOrg() {
    LimitsService.Overview o = new LimitsService.Overview();
    o.main.add(LimitsService.item('DataStorageMB', 'Data storage', null, 'MB', 910, 1000));
    o.main.add(LimitsService.item('DailyApiRequests', 'API requests (24 h)', null, '', 96000, 100000));
    o.main.add(LimitsService.item('FileStorageMB', 'File storage', null, 'MB', 400, 1000));
    o.code.add(LimitsService.item('ScheduledJobs', 'Scheduled Apex jobs', null, '', 5, 100));
    o.licenses.add(LimitsService.item('UL:Salesforce', 'Salesforce', null, '', 10, 10));
    o.fileLinks.add(LimitsService.item('FileLinks', 'Public file links', null, '', 9, null));
    return o;
  }

  private static User manager() {
    return LimitsTestData.user(
      'slmgr',
      new List<String>{ LimitsTestData.MANAGER },
      true
    );
  }

  private static void turnOn(Integer level, Id recipient) {
    insert new Limits_Alert_Setting__c(
      SetupOwnerId = UserInfo.getOrganizationId(),
      Enabled__c = true,
      Level__c = level,
      Recipients__c = recipient
    );
  }

  @IsTest
  static void emailsTheLimitsOverTheLevelFullestFirst() {
    User m = manager();
    turnOn(90, m.Id);
    LimitsAlerts.testOverview = busyOrg();
    LimitsAlerts.testSendResult = true;
    Date today = Date.newInstance(2026, 12, 8);
    System.runAs(m) {
      Assert.isTrue(LimitsAlerts.canChange(), 'the manager may change the alerts');
      Assert.areEqual(2, LimitsAlerts.check(today));
      Assert.areEqual(1, LimitsAlerts.testSent.size(), 'one email per person');
      Messaging.SingleEmailMessage msg = LimitsAlerts.testSent[0];
      Assert.areEqual(m.Id, msg.getTargetObjectId());
      Assert.isFalse(msg.getSaveAsActivity());
      Assert.isTrue(msg.getSubject().startsWith('Salesforce Limits: 2 limits are at 90% or more'), msg.getSubject());
      String body = msg.getPlainTextBody();
      Assert.isTrue(body.indexOf('API requests') < body.indexOf('Data storage'), 'fullest first: ' + body);
      Assert.isFalse(body.contains('File storage'));
      Assert.isFalse(body.contains('Salesforce:'), 'licenses never alert');
      Assert.isTrue(body.contains('/lightning/n/'), body);
      Assert.isTrue(msg.getHtmlBody().contains('<table'));
      Limits_Alert_Setting__c s = LimitsAlerts.settings();
      Assert.areEqual(today, s.Last_Sent_On__c, 'saved by the manager');
      Assert.areEqual(2, s.Last_Count__c);

      // the same day with the same limits: no second email
      Assert.areEqual(0, LimitsAlerts.check(today));
      Assert.areEqual(1, LimitsAlerts.testSent.size());
      // one more limit crosses the level the same day: another email
      LimitsAlerts.testOverview.main.add(
        LimitsService.item('SingleEmail', 'Single emails (today)', null, '', 4900, 5000)
      );
      Assert.areEqual(3, LimitsAlerts.check(today));
      // the next day: the email again
      Assert.areEqual(3, LimitsAlerts.check(today.addDays(1)));
      Assert.areEqual(3, LimitsAlerts.testSent.size());
    }
  }

  @IsTest
  static void theJobStopsWhenItsOwnerMayNoLongerManageTheAlerts() {
    // the job runs as the person who turned the alerts on; this one has only the Viewer permission set
    User v = LimitsTestData.user('slvwr', new List<String>{ LimitsTestData.VIEWER }, true);
    turnOn(90, v.Id);
    LimitsAlerts.testOverview = busyOrg();
    LimitsAlerts.testSendResult = true;
    System.runAs(v) {
      Assert.isFalse(LimitsAlerts.canChange());
      Assert.areEqual(0, LimitsAlerts.check(Date.newInstance(2026, 12, 8)));
    }
    Assert.isTrue(LimitsAlerts.testSent.isEmpty(), 'no email');
    Assert.isNull(LimitsAlerts.settings().Last_Sent_On__c, 'nothing written');
    System.runAs(v) {
      try {
        LimitsAlerts.save(LimitsAlerts.settings());
        Assert.fail('a viewer cannot write the setting');
      } catch (LimitsAlerts.LimitsAlertsException e) {
        Assert.isTrue(e.getMessage().contains('Not allowed'), e.getMessage());
      }
    }
  }

  @IsTest
  static void nothingWhenOffEmptyOrTheEmailFails() {
    User m = manager();
    LimitsAlerts.testOverview = busyOrg();
    LimitsAlerts.testSendResult = true;
    Date today = Date.newInstance(2026, 12, 8);
    System.runAs(m) {
      Assert.areEqual(0, LimitsAlerts.check(today), 'never turned on');
    }
    turnOn(99, m.Id);
    System.runAs(m) {
      Assert.areEqual(0, LimitsAlerts.check(today), 'nothing at 99 %');
    }
    Limits_Alert_Setting__c s = LimitsAlerts.settings();
    s.Level__c = 90;
    s.Recipients__c = null;
    update s;
    System.runAs(m) {
      Assert.areEqual(0, LimitsAlerts.check(today), 'nobody to email');
    }
    s.Recipients__c = m.Id;
    update s;
    LimitsAlerts.testSendResult = false;
    System.runAs(m) {
      Assert.areEqual(0, LimitsAlerts.check(today), 'the send failed');
    }
    Assert.isNull(LimitsAlerts.settings().Last_Sent_On__c, 'tried again next hour');
    Assert.isTrue(LimitsAlerts.testSent.size() > 0);
  }

  @IsTest
  static void dueRecipientsAndTheTestEmail() {
    Limits_Alert_Setting__c s = new Limits_Alert_Setting__c();
    Date today = Date.newInstance(2026, 12, 8);
    Assert.isFalse(LimitsAlerts.due(s, today, 0));
    Assert.isTrue(LimitsAlerts.due(s, today, 1));
    s.Last_Sent_On__c = today;
    s.Last_Count__c = 2;
    Assert.isFalse(LimitsAlerts.due(s, today, 2));
    Assert.isTrue(LimitsAlerts.due(s, today, 3));
    Assert.isTrue(LimitsAlerts.due(s, today.addDays(1), 1));
    Assert.areEqual(LimitsAlerts.DEFAULT_LEVEL, LimitsAlerts.levelOf(s));

    String me = UserInfo.getUserId();
    List<Id> ids = LimitsAlerts.recipientIds(me + ', ' + me + ',nope,001000000000000AAA,');
    Assert.areEqual(new List<Id>{ me }, ids, 'users only, once');
    Assert.isTrue(LimitsAlerts.recipientIds(null).isEmpty());
    List<String> many = new List<String>();
    for (Integer i = 0; i < 15; i++) {
      many.add('005' + String.valueOf(i + 1).leftPad(12, '0'));
    }
    Assert.areEqual(
      LimitsAlerts.MAX_RECIPIENTS,
      LimitsAlerts.recipientIds(String.join(many, ',')).size(),
      'at most 10 people, even if more were stored'
    );

    List<Messaging.SingleEmailMessage> msgs = LimitsAlerts.messages(
      new List<Id>{ me },
      new List<LimitsService.Item>(),
      90,
      true
    );
    Assert.isTrue(msgs[0].getSubject().startsWith('[Test] '), msgs[0].getSubject());
    Assert.isTrue(msgs[0].getPlainTextBody().contains('No limit'));
    Assert.isFalse(LimitsAlerts.send(new List<Messaging.SingleEmailMessage>()));
    // a real send: true, or false when this org can't send email (deliverability off)
    LimitsAlerts.send(msgs);
  }

  @IsTest
  static void theHourlyJobStartsOnceStopsAndRuns() {
    User m = manager();
    System.runAs(m) {
      Assert.isFalse(LimitsAlerts.isScheduled());
      Test.startTest();
      LimitsAlerts.schedule();
      LimitsAlerts.schedule();
      Assert.areEqual(
        1,
        [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :LimitsAlerts.JOB_NAME]
      );
      LimitsAlerts.unschedule();
      Assert.isFalse(LimitsAlerts.isScheduled());
      LimitsAlerts.unschedule();
      // what the job does each hour (alerts off: nothing)
      new LimitsAlerts().execute(null);
      Test.stopTest();
    }
    Assert.isTrue(LimitsAlerts.tabUrl().endsWith('Salesforce_Limits'));
  }
}
