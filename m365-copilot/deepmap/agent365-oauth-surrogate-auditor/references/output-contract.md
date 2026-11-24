# Output contract

## Audit summary
One row for Work IQ, environment, OAuth vault/reference, and every MCP server. Include status, actual ID, surrogate ID, authoritative source, evidence, and blocker.

## Verified fill-in values
Return only actual values:
```text
WORK_IQ_REGISTRATION_STATE=
AGENT365_ENVIRONMENT_ID=
OAUTH_VAULT_REFERENCE_ID=
TEAMS_MCP_REGISTRATION_ID=
TEAMS_MCP_URL=
CALENDAR_MCP_REGISTRATION_ID=
CALENDAR_MCP_URL=
ODSP_MCP_REGISTRATION_ID=
ODSP_MCP_URL=
```
Omit unverified lines.

## Provisioning surrogate bundle
Include metadata-only surrogates for all unresolved objects and exact required returned fields.

## Validation
Include credential-detector result, tenant-boundary result, provenance validation, and health-evidence validation.
