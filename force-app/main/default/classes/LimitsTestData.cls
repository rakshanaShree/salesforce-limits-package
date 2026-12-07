/**
 * Test users for the Salesforce Limits tests. They are not admins on purpose: installing the package "for admins
 * only" gives the System Administrator profile every package permission, and admins skip most access checks, so
 * only non-admin users show that the permission sets and the checks in the code really work.
 */
@IsTest
public class LimitsTestData {
  public static final String VIEWER = 'Salesforce_Limits_Viewer';
  public static final String MANAGER = 'Salesforce_Limits_Manager';

  /**
   * A non-admin user with the given package permission sets. viewSetup = true adds the user permission
   * "View Setup and Configuration" (the README asks admins to give it to people who use the tab).
   */
  public static User user(String alias, List<String> permissionSets, Boolean viewSetup) {
    User u = new User(
      Alias = alias,
      Email = alias + '@example.com',
      EmailEncodingKey = 'UTF-8',
      FirstName = 'Test',
      LastName = alias.capitalize(),
      LanguageLocaleKey = 'en_US',
      LocaleSidKey = 'en_US',
      ProfileId = nonAdminProfile(),
      TimeZoneSidKey = 'Asia/Kolkata',
      Username = alias + '-' + Crypto.getRandomInteger() + '@example.com'
    );
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert u;
      List<PermissionSetAssignment> psas = new List<PermissionSetAssignment>();
      for (PermissionSet ps : [
        SELECT Id
        FROM PermissionSet
        WHERE Name IN :permissionSets AND NamespacePrefix = :namespace()
      ]) {
        psas.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id));
      }
      if (viewSetup == true) {
        PermissionSet vs = new PermissionSet(
          Name = 'SL_Test_View_Setup_' + alias,
          Label = 'SL Test View Setup ' + alias,
          PermissionsViewSetup = true,
          PermissionsViewRoles = true
        );
        insert vs;
        psas.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = vs.Id));
      }
      insert psas;
    }
    return u;
  }

  /** A Salesforce-license profile that is not an admin's (Standard User in most orgs). */
  public static Id nonAdminProfile() {
    return [
      SELECT Id
      FROM Profile
      WHERE
        UserLicense.Name = 'Salesforce'
        AND PermissionsModifyAllData = FALSE
        AND PermissionsCustomizeApplication = FALSE
        AND PermissionsViewSetup = FALSE
      ORDER BY Name
      LIMIT 1
    ]
    .Id;
  }

  /** The package's namespace when installed (sflimits), null in a plain org. */
  public static String namespace() {
    String cls = String.valueOf(LimitsTestData.class);
    return cls.contains('.') ? cls.substringBefore('.') : null;
  }
}
