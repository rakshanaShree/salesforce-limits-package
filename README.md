# Salesforce Limits — managed package

Every limit and license of your Salesforce org in one Lightning tab, with email alerts before a limit runs out.

On a busy enterprise org, with many integrations, flows, batch jobs and millions of records, one limit can quietly
stop the business: API requests run out and integrations fail, or data storage fills up and records can't be saved.
Salesforce Limits shows them all in one place and emails your admins when one is nearly full.

![The Salesforce Limits tab](docs/images/salesforce-limits-tab.png)

Also available as a browser extension for Chrome and Edge, which works in any org with nothing installed:
[rakshanaShree/salesforce-limits](https://github.com/rakshanaShree/salesforce-limits).

## What it shows

- **Closest to the limit:** the three fullest limits at the top, in green, orange or red.
- **Storage and daily limits:** data and file storage, API requests, async Apex, platform events, single and mass
  emails, workflow emails, Bulk API, public file link views and bandwidth, permission sets.
- **Licenses:** user and permission set licenses with seats in use; "Show unused licenses" lists the rest.
- **Code and jobs:** Apex code size against the 6,000,000-character limit, static resources, scheduled Apex jobs.
- **Public file links:** how many, how often they were opened, and the most opened ones.
- **All other org limits** (60+), fullest first, with a search box.
- **Email alerts:** every hour, limits at the chosen level (75–95 %) are emailed to the people you pick (up to 10).
  At most one email a day, plus another the same day only when more limits cross the level. Licenses never alert.
  The emails go to users by user Id, so they don't use the org's daily email limit.

## Install and set up

1. Install version 1.0.0 (AppExchange listing coming):
   - Production or Developer Edition: https://login.salesforce.com/packaging/installPackage.apexp?p0=04tdN000000UP93QAG
   - Sandbox: https://test.salesforce.com/packaging/installPackage.apexp?p0=04tdN000000UP93QAG

   Choose **Install for Admins Only**, then give other people a permission set.
2. Assign a permission set:
   - **Salesforce Limits Viewer:** sees the app and tab.
   - **Salesforce Limits Manager:** also turns the alerts on or off and chooses who gets them.

   Licenses, Apex code size, static resources and scheduled jobs also need the user permission **View Setup and
   Configuration** (admins have it). Without it those parts are left out with a note; the rest still shows.
3. Open the **Salesforce Limits** app. To get alerts, a manager picks the level and the people, then presses **Save**.
   **Send a test email** checks that email works (Setup → Deliverability must allow email).

## Security and privacy

- **Nothing leaves the org.** No callouts, no external services, no tracking.
- **Your own access.** Every query runs in user mode (`WITH USER_MODE`) and every class is `with sharing`, so people
  see only what their own permissions allow.
- **Read-only, except two things:** the package's own protected custom setting (alert level, people, last email day),
  written only by its own code after checking the **Manage Limit Alerts** custom permission; and the alert emails.
  The hourly job checks every time that the manager who turned alerts on is still allowed to.
- **One scheduled job,** "Salesforce Limits alerts", only while alerts are on. It runs as the manager who turned them
  on. Turning alerts off removes it.
- **Uninstall** removes everything: the custom setting, the job's class, the tab and the permission sets. Remove the
  scheduled job first (turn alerts off), as Salesforce asks for any scheduled Apex.

Details for security reviewers: [docs/SECURITY-REVIEW.md](docs/SECURITY-REVIEW.md). To report a security problem,
see [SECURITY.md](SECURITY.md).

## What's inside

| Component | Purpose |
| --- | --- |
| `LimitsService` (Apex) | Reads the limits: `OrgLimits`, UserLicense, PermissionSetLicense, ApexClass, ApexTrigger, StaticResource, CronTrigger, ContentDistribution, all in user mode |
| `LimitsAlerts` (Apex, Schedulable) | The hourly check and the alert email |
| `LimitsController` (Apex) | The tab's server calls; alert changes need Manage Limit Alerts |
| `limitsBoard`, `limitTile` (LWC) | The tab |
| `Limits_Alert_Setting__c` | Protected hierarchy custom setting: on/off, level, people, last email |
| `Manage_Limit_Alerts` | Custom permission for changing the alerts |
| `Salesforce_Limits_Viewer`, `Salesforce_Limits_Manager` | Permission sets |
| `Salesforce_Limits` | Lightning app and tab |

## Develop

Needs the Salesforce CLI and Node.js 18 or later.

```bash
npm install
npm test                                  # Jest tests for the tab
sf org create scratch -f config/project-scratch-def.json -a SFLIMITS -y 7
sf project deploy start -o SFLIMITS
sf apex run test -o SFLIMITS --test-level RunLocalTests --code-coverage
npm run scan                              # Salesforce Code Analyzer (settings in code-analyzer.yml)
```

## License

[MIT](LICENSE) © 2026 Rakshana. Not affiliated with or endorsed by Salesforce. Salesforce is a trademark of
Salesforce, Inc.
