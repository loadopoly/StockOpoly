# Output template

## Fill-in values
```text
AGENT365_ENVIRONMENT_ID=<verified value only>
ENTRA_CLIENT_ID=<verified value only>
ENTRA_APPLICATION_OBJECT_ID=<verified value only>
ENTRA_SERVICE_PRINCIPAL_ID=<verified value only>
OAUTH_VAULT_REFERENCE_ID=<verified value only>
TEAMS_MCP_REGISTRATION_ID=<verified value only>
TEAMS_MCP_URL=<verified value only>
CALENDAR_MCP_REGISTRATION_ID=<verified value only>
CALENDAR_MCP_URL=<verified value only>
ODSP_MCP_REGISTRATION_ID=<verified value only>
ODSP_MCP_URL=<verified value only>
```
Omit unverified lines rather than filling them with placeholders.

## Object metadata
One row per actual object. Include object type, immutable ID, display name, environment, ownership, auth, grants/consent, state/health, authoritative source, and retrieval time.

## Unresolved fields
State `not registered`, `permission blocked`, `connector unavailable`, `not applicable`, or `ambiguous`. Include the exact failed lookup and minimum read-only access needed.
