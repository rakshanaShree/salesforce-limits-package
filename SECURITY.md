# Security

## Reporting a problem

If you find a security problem in the Salesforce Limits package, please **don't open a public issue**. Report it
privately through this repository's **Security → Report a vulnerability** page (GitHub private vulnerability
reporting). You'll get a reply within a few days, and a fixed package version is released as soon as it's ready.

## Supported versions

Only the latest released package version is supported. Upgrade from the install link of the latest release.

## How the package handles your data

Nothing leaves your org: no callouts and no tracking. It reads limits with each user's own access and stores only
its alert settings in a protected custom setting. Details: [Security and privacy](README.md#security-and-privacy)
and [docs/SECURITY-REVIEW.md](docs/SECURITY-REVIEW.md).
