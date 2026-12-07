@IsTest
private class LimitsControllerTest {
  private static User viewer() {
    return LimitsTestData.user('slviewr', new List<String>{ LimitsTestData.VIEWER }, true);
  }

  private static User manager() {
    return LimitsTestData.user('slmangr', new List<String>{ LimitsTestData.MANAGER }, true);
  }

  @IsTest
  static void aViewerSeesTheLimitsButCantChangeTheAlerts() {
    User v = viewer();
    System.runAs(v) {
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
            LimitsController.saveAlertSettings(true, 90, new List<Id>{ v.Id });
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
  static void withoutSetupAccessTheRestStillShowsWithANote() {
    User v = LimitsTestData.user('slnoset', new List<String>{ LimitsTestData.VIEWER }, false);
    System.runAs(v) {
      LimitsService.Overview o = LimitsController.getOverview();
      Assert.isFalse(o.main.isEmpty(), 'org limits need no setup access');
      Assert.isFalse(o.notes.isEmpty(), 'the hidden parts are named');
      for (String n : o.notes) {
        Assert.isTrue(n.contains(':'), n);
      }
    }
  }

  @IsTest
  static void aManagerTurnsTheAlertsOnFindsPeopleAndTestsThem() {
    User m = manager();
    User other = LimitsTestData.user('slother', new List<String>(), false);
    System.runAs(m) {
      List<LimitsController.Person> found = LimitsController.findPeople('Test Slother');
      Assert.areEqual(1, found.size(), 'by full name');
      Assert.areEqual(other.Id, found[0].id);
      Assert.areEqual(1, LimitsController.findPeople('Slother').size(), 'by last name');
      Assert.areEqual(1, LimitsController.findPeople('slother@exam').size(), 'by email');
      Assert.isTrue(LimitsController.findPeople('s').isEmpty(), 'two letters at least');
      Assert.isTrue(LimitsController.findPeople('%').isEmpty());
      Assert.isTrue(LimitsController.findPeople('%_').isEmpty(), '% and _ match only themselves');
      Assert.isTrue(LimitsController.findPeople(null).isEmpty());
      Assert.isTrue(LimitsController.findPeople('x'.repeat(500)).isEmpty(), 'long text is cut, not an error');

      Test.startTest();
      LimitsController.AlertSettings a = LimitsController.saveAlertSettings(
        true,
        85,
        new List<Id>{ other.Id, m.Id, other.Id }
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
    Limits_Alert_Setting__c s = LimitsAlerts.settings();
    Assert.areEqual(85, s.Level__c, 'saved by the manager');
    Assert.areEqual(String.valueOf(other.Id), s.Recipients__c);
  }

  @IsTest
  static void mistakesAreExplained() {
    User m = manager();
    List<Id> eleven = new List<Id>();
    for (Integer i = 0; i < 11; i++) {
      eleven.add('005' + String.valueOf(i + 1).leftPad(12, '0'));
    }
    System.runAs(m) {
      List<String> said = new List<String>();
      for (Integer step = 0; step < 6; step++) {
        try {
          if (step == 0) {
            LimitsController.saveAlertSettings(true, 20, new List<Id>{ m.Id });
          } else if (step == 1) {
            LimitsController.saveAlertSettings(true, null, new List<Id>{ m.Id });
          } else if (step == 2) {
            LimitsController.saveAlertSettings(true, 90, new List<Id>());
          } else if (step == 3) {
            LimitsController.saveAlertSettings(true, 90, null);
          } else if (step == 4) {
            LimitsController.saveAlertSettings(true, 90, eleven);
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
      Assert.isTrue(said[4].contains('at most 10'), said[4]);
      Assert.isTrue(said[5].contains('Save at least one person'), said[5]);
      // off with nobody picked is fine
      Assert.isFalse(LimitsController.saveAlertSettings(false, 90, null).enabled);
    }
  }
}
