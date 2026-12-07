# Salesforce Limits — security review notes

For the AppExchange security review team. The solution is a free managed package with no external components.

## Solution overview

| | |
| --- | --- |
| Type | Managed package (second-generation), free |
| External endpoints | None. No callouts, no Named Credentials, no Remote Site Settings, no external JavaScript |
| Session IDs | Never read or used |
| Guest / Experience Cloud access | None. The package has no site pages, and no permission set for guest users |
| Data stored | One protected hierarchy custom setting (`Limits_Alert_Setting__c`): alert on/off, level, up to 10 user Ids, the day and count of the last alert |
| Asynchronous work | One scheduled Apex job, "Salesforce Limits alerts", only while alerts are on |
| Email | `Messaging.SingleEmailMessage` to internal users by `setTargetObjectId`, `setSaveAsActivity(false)` |
| Source | Public: https://github.com/rakshanaShree/salesforce-limits-package |

## How access is enforced

- **Sharing:** every Apex class is `with sharing`. There is no `without sharing` or `inherited sharing` code.
- **CRUD/FLS:** every SOQL query uses `WITH USER_MODE` (UserLicense, PermissionSetLicense, ApexClass, ApexTrigger,
  StaticResource, CronTrigger, ContentDistribution, User). A user without access to a part (for example without
  "View Setup and Configuration") gets that part left out with a note, not an error and not elevated access.
- **SOQL injection:** all queries are static with bind variables. The only user input in a query is the people
  search term (`LimitsController.findPeople`), bound as a variable; `%`, `_` and `\` in it are escaped.
- **Authorization for changes:** `saveAlertSettings`, `findPeople` and `sendTestAlert` call
  `LimitsAlerts.canChange()` first and refuse without it: the `Manage_Limit_Alerts` custom permission
  (`FeatureManagement.checkPermission`) and read access to the alert setting. Both are only in the
  **Salesforce Limits Manager** permission set. `LimitsAlerts.save()`, the only code that writes the setting, checks
  `canChange()` again itself.
- **The scheduled job re-checks its owner:** it runs as the manager who turned the alerts on, and calls
  `canChange()` every hour before reading limits or sending email. If that person lost the permission set, the job
  sends nothing and writes nothing.
- **XSS:** the LWC renders text through template bindings only (no `lwc:dom="manual"`, no `innerHTML`). The alert
  email's HTML body escapes every value with `escapeHtml4()`.
- **Input validation:** level must be 50–99; recipient Ids are de-duplicated and capped at 10 **before** any query,
  then must be active internal users (re-read in user mode before saving); stored Ids are re-validated when read
  (`LimitsAlerts.recipientIds`); the people search text is cut to 80 characters and needs at least 2.

## Items the scanner may raise, explained

| Finding | Where | Why it's safe |
| --- | --- | --- |
| DML in system mode (`upsert as system`) | `LimitsAlerts.save` (called by `LimitsController.saveAlertSettings` and the hourly `LimitsAlerts.check`) | The record is the package's own **protected** hierarchy custom setting: internal configuration, not customer data, and not readable or writable by subscriber users outside the package. Creating or editing a custom setting in user mode needs "Customize Application", which a manager shouldn't need, so authorization is enforced explicitly instead: `save()` refuses unless `canChange()` (custom permission + access granted by the Manager permission set's `customSettingAccesses`). No user-supplied field names; values are validated first. All other data access is in user mode. |
| Email sending | `LimitsAlerts.send` | Recipients are internal users chosen by a manager (custom permission required), at most 10. Content is the org's own limit figures, HTML-escaped. |
| `System.schedule` / `System.abortJob` | `LimitsAlerts.schedule/unschedule` | Only called from `saveAlertSettings` after the permission check; one job with a fixed name and a fixed hourly cron. |
| Query without WHERE/LIMIT (`AvoidNonRestrictiveQueries`) | `LimitsService.addFileLinks` | An aggregate (`COUNT`, `SUM`) over ContentDistribution, in user mode; returns one row. |
| Complexity, long parameter lists, Boolean parameters, ApexDoc, hard-coded CSS values | various | Code quality rules, not security. |

## Tests

All Apex tests run as **non-admin users** (Standard User profile plus the package permission sets), because
installing "for admins only" gives the System Administrator profile every package permission and admins bypass most
checks. They prove: a viewer sees the limits but every change is refused; a user without "View Setup and
Configuration" gets the rest of the page with notes; a manager can save, search and send a test; the job stops when
its owner is no longer a manager; 11 recipients, a bad level and a long search are refused or cut. 12 Apex tests,
93% coverage; 9 Jest tests for the tab.

## Scans

- **Salesforce Code Analyzer v5** (`npm run scan`, rules: Recommended + Security, engines PMD, ESLint, RetireJS,
  Regex, CPD and Salesforce Graph Engine): **0 security violations**; Graph Engine: 194 paths from all 5 entry
  points analysed, 0 violations.
  The remaining warnings are the quality rules listed above. Report: `code-analyzer-report.html` (attached to the
  submission).
- **No external endpoints**, so no DAST scan (OWASP ZAP / Burp) applies.

## Test environment for reviewers

A Developer Edition org with the released package installed, both permission sets assigned to the reviewer user,
and alerts set up. Login details are given in the submission form, not here.

## Steps to see every feature

1. App Launcher → **Salesforce Limits**.
2. The tab shows the limits; **Refresh** reads them again; the search box filters "All other org limits".
3. **Email alerts** card: pick a level and a person, **Save** (starts the hourly job), **Send a test email**.
4. Log in as a user with only **Salesforce Limits Viewer**: the limits show; the alert form doesn't, and the server
   methods refuse changes.
5. Turn alerts off and **Save**: the scheduled job is removed (Setup → Scheduled Jobs).
