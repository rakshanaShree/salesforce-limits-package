@IsTest
private class LimitsControllerTest {
  /**
   * A user for the test. admin = false: a profile that isn't an admin's, because installing the package
   * "for admins only" gives the System Administrator profile every package permission, Manage Limit Alerts included.
   */
  private static User person(String alias, String permissionSet, Boolean admin) {
    Id profileId = admin
      ? UserInfo.getProfileId()
      : [
          SELECT Id
          FROM Profile
          WHERE
            UserLicense.Name = 'Salesforce'
            AND PermissionsModifyAllData = FALSE
            AND PermissionsCustomizeApplication = FALSE
          ORDER BY Name
          LIMIT 1
        ]
        .Id;
    User u = new User(
      Alias = alias,
      Email = alias + '@example.com',
      EmailEncodingKey = 'UTF-8',
      FirstName = 'Test',
      LastName = alias.capitalize(),
      LanguageLocaleKey = 'en_US',
      LocaleSidKey = 'en_US',
      ProfileId = profileId,
      TimeZoneSidKey = 'Asia/Kolkata',
      Username = alias + '-' + System.now().getTime() + '@example.com'
    );
    insert u;
    if (permissionSet != null) {
      insert new PermissionSetAssignment(
        AssigneeId = u.Id,
        PermissionSetId = [
          SELECT Id
          FROM PermissionSet
          WHERE Name = :permissionSet AND NamespacePrefix = :namespace()
          LIMIT 1
        ]
        .Id
      );
    }
    return u;
  }

  /** The package's namespace when installed (sflimits), null in a plain org. */
  private static String namespace() {
    String cls = String.valueOf(LimitsControllerTest.class);
    return cls.contains('.') ? cls.substringBefore('.') : null;
  }

  @IsTest
  static void aViewerSeesTheLimitsButCantChangeTheAlerts() {
    User viewer = person('slviewr', 'Salesforce_Limits_Viewer', false);
    System.runAs(viewer) {
      LimitsService.Overview o = LimitsController.getOverview();
      Assert.isFalse(o.main.isEmpty());
      LimitsController.AlertSettings a = LimitsController.getAlertSettings();
      Assert.isFalse(a.canManage);
      Assert.isFalse(a.enabled);
      Assert.areEqual(LimitsAlerts.DEFAULT_LEVEL, a.level);
      Assert.areEqual(LimitsAlerts.MAX_RECIPIENTS, a.maxRecipients);
      for (Integer step = 0; step < 3; step++) {
        try {
          if (step == 0) {
            LimitsController.saveAlertSettings(true, 90, new List<Id>{ viewer.Id });
          } else if (step == 1) {
            LimitsController.findPeople('Test');
          } else {
            LimitsController.sendTestAlert();
          }
          Assert.fail('a viewer cannot do step ' + step);
        } catch (AuraHandledException e) {
          Assert.isTrue(e.getMessage().contains('Manager'), e.getMessage());
        }
      }
    }
    Assert.isNull(LimitsAlerts.settings().Id, 'nothing saved');
  }

  @IsTest
  static void aManagerTurnsTheAlertsOnFindsPeopleAndTestsThem() {
    User manager = person('slmangr', 'Salesforce_Limits_Manager', true);
    User other = person('slother', null, true);
    System.runAs(manager) {
      List<LimitsController.Person> found = LimitsController.findPeople('Test Slother');
      Assert.areEqual(1, found.size(), 'by full name');
      Assert.areEqual(other.Id, found[0].id);
      Assert.areEqual(1, LimitsController.findPeople('Slother').size(), 'by last name');
      Assert.areEqual(1, LimitsController.findPeople('slother@exam').size(), 'by email');
      Assert.isTrue(LimitsController.findPeople('s').isEmpty(), 'two letters at least');
      Assert.isTrue(LimitsController.findPeople('%').isEmpty());
      Assert.isTrue(LimitsController.findPeople(null).isEmpty());

      Test.startTest();
      LimitsController.AlertSettings a = LimitsController.saveAlertSettings(
        true,
        85,
        new List<Id>{ other.Id, manager.Id, other.Id }
      );
      Assert.isTrue(a.canManage);
      Assert.isTrue(a.enabled);
      Assert.areEqual(85, a.level);
      Assert.areEqual(2, a.recipients.size(), 'each person once, in order');
      Assert.areEqual(other.Id, a.recipients[0].id);
      Assert.isTrue(a.scheduled, 'the hourly job started');

      LimitsAlerts.testSendResult = true;
      Assert.areEqual(2, LimitsController.sendTestAlert());
      Assert.isTrue(LimitsAlerts.testSent[0].getSubject().startsWith('[Test] '));
      LimitsAlerts.testSendResult = false;
      try {
        LimitsController.sendTestAlert();
        Assert.fail('the send failed');
      } catch (AuraHandledException e) {
        Assert.isTrue(e.getMessage().contains('Deliverability'), e.getMessage());
      }

      a = LimitsController.saveAlertSettings(false, 85, new List<Id>{ other.Id });
      Assert.isFalse(a.enabled);
      Assert.isFalse(a.scheduled, 'the hourly job stopped');
      Test.stopTest();
    }
  }

  @IsTest
  static void mistakesAreExplained() {
    User manager = person('slmangr', 'Salesforce_Limits_Manager', true);
    System.runAs(manager) {
      List<String> said = new List<String>();
      for (Integer step = 0; step < 5; step++) {
        try {
          if (step == 0) {
            LimitsController.saveAlertSettings(true, 20, new List<Id>{ manager.Id });
          } else if (step == 1) {
            LimitsController.saveAlertSettings(true, null, new List<Id>{ manager.Id });
          } else if (step == 2) {
            LimitsController.saveAlertSettings(true, 90, new List<Id>());
          } else if (step == 3) {
            LimitsController.saveAlertSettings(true, 90, null);
          } else {
            LimitsController.sendTestAlert();
          }
          Assert.fail('step ' + step + ' is a mistake');
        } catch (AuraHandledException e) {
          said.add(e.getMessage());
        }
      }
      Assert.isTrue(said[0].contains('between 50% and 99%'), said[0]);
      Assert.isTrue(said[1].contains('between'), said[1]);
      Assert.isTrue(said[2].contains('at least one person'), said[2]);
      Assert.isTrue(said[3].contains('at least one person'), said[3]);
      Assert.isTrue(said[4].contains('Save at least one person'), said[4]);
      // off with nobody picked is fine
      Assert.isFalse(LimitsController.saveAlertSettings(false, 90, null).enabled);
    }
  }
}
