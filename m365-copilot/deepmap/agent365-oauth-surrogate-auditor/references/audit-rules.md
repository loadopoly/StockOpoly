# Audit rules

| Target | Authoritative source | Minimum verified evidence |
|---|---|---|
| Work IQ registration | Microsoft 365/Agent 365 administration | tenant-scoped registration or entitlement record |
| Agent 365 environment ID | Agent 365 or Power Platform environment API | immutable environment object returned by API |
| OAuth vault reference | Copilot/Power Platform deployment connection | returned OAuth/reference and connection-reference objects |
| MCP registration ID | Agent 365 MCP registry | registration object with environment ID and canonical URL |

`Not Found` is permitted only after complete authoritative enumeration. Otherwise use `permission-blocked`, `connector-unavailable`, or `proposed-only`.

A surrogate can request provisioning but cannot establish that an object exists or is enabled.
