# Output contract

## Detection matrix
For each proposed object: proposed identity, candidates, classification, property differences, authoritative source, and evidence.

## Confirmed change set
For each operation: ID, dependency, action, target, exact requested properties, permissions, risk, rollback, confirmation status, and expected returned metadata.

## Provisioning results
For each successful operation: object type, display name, immutable ID, client/app ID where applicable, parent environment, created/reused state, source response, and timestamp.

## Fill-in values
Return only verified values:
```text
AGENT365_ENVIRONMENT_ID=
ENTRA_CLIENT_ID=
ENTRA_APPLICATION_OBJECT_ID=
ENTRA_SERVICE_PRINCIPAL_ID=
OAUTH_VAULT_REFERENCE_ID=
TEAMS_MCP_REGISTRATION_ID=
TEAMS_MCP_URL=
CALENDAR_MCP_REGISTRATION_ID=
CALENDAR_MCP_URL=
ODSP_MCP_REGISTRATION_ID=
ODSP_MCP_URL=
```
Omit unresolved lines.

## Verification
Include grant resolution, consent state, MCP initialize/tools/list/smoke test, manifest placeholder scan, and repository verification.

## Pending work
List blocked or unsupported operations and the exact administrative fulfillment payload needed. Never mark these completed.
