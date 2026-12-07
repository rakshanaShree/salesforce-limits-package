@IsTest
private class LimitsServiceTest {
  @IsTest
  static void readsTheOrgLimitsAndTheRest() {
    Test.startTest();
    LimitsService.Overview o = LimitsService.overview();
    Test.stopTest();
    Assert.isFalse(o.main.isEmpty(), 'storage and daily limits');
    Assert.areEqual('DataStorageMB', o.main[0].key, 'data storage first');
    Assert.areEqual('MB', o.main[0].unit);
    Assert.isFalse(o.more.isEmpty(), 'every other org limit');
    for (LimitsService.Item i : o.more) {
      Assert.isTrue(i.max > 0, i.key + ' has a limit');
      Assert.isFalse(
        LimitsService.MAIN.containsKey(i.key),
        i.key + ' is shown once'
      );
    }
    // an admin running the test can read everything else
    Assert.areEqual(3, o.code.size(), String.valueOf(o.notes));
    Assert.areEqual(2, o.fileLinks.size());
    Assert.isTrue(o.notes.isEmpty(), String.valueOf(o.notes));
    Assert.isNotNull(o.asOf);
    Assert.areEqual(UserInfo.getOrganizationName(), o.orgName);
    Assert.areEqual(
      o.main.size() + o.more.size() + o.code.size(),
      LimitsService.alertable(o).size(),
      'licenses never alert'
    );
  }

  @IsTest
  static void someoneWithoutSetupAccessSeesTheRestWithANote() {
    User u = new User(
      Alias = 'slview',
      Email = 'viewer@example.com',
      EmailEncodingKey = 'UTF-8',
      LastName = 'Viewer',
      LanguageLocaleKey = 'en_US',
      LocaleSidKey = 'en_US',
      ProfileId = [
        SELECT Id
        FROM Profile
        WHERE Name IN ('Standard User', 'Minimum Access - Salesforce')
        ORDER BY Name DESC
        LIMIT 1
      ]
      .Id,
      TimeZoneSidKey = 'Asia/Kolkata',
      Username = 'sl-viewer-' + System.now().getTime() + '@example.com'
    );
    insert u;
    System.runAs(u) {
      LimitsService.Overview o = LimitsService.overview();
      Assert.isFalse(o.main.isEmpty(), 'org limits need no setup access');
      for (String n : o.notes) {
        Assert.isTrue(n.contains(':'), n);
      }
    }
  }

  @IsTest
  static void percentsNamesAndTestClasses() {
    LimitsService.Item i = LimitsService.item('K', 'L', null, '', 95, 100);
    Assert.areEqual(95, i.percent);
    Assert.areEqual(66, LimitsService.item('K', 'L', null, '', 2, 3).percent);
    Assert.isNull(LimitsService.item('K', 'L', null, '', 5, null).percent);
    Assert.isNull(LimitsService.item('K', 'L', null, '', 5, 0).percent);
    Assert.areEqual(0, LimitsService.item('K', 'L', null, '', null, 10).used);
    Assert.areEqual(
      'Daily Bulk V2 Query Jobs',
      LimitsService.readable('DailyBulkV2QueryJobs')
    );
    Assert.isTrue(LimitsService.isTestName('AccountTest'));
    Assert.isTrue(LimitsService.isTestName('AccountTests'));
    Assert.isTrue(LimitsService.isTestName('TestData'));
    Assert.isFalse(LimitsService.isTestName('Contest'.capitalize() + 'Rules'));
    Assert.isFalse(LimitsService.isTestName(null));
    Assert.isTrue(LimitsService.apexCodeSize() >= 0);
  }
}
