# Object correlation model

| Need | Authoritative object/property |
|---|---|
| Client ID | Microsoft Graph `application.appId` |
| Application object ID | Microsoft Graph `application.id` |
| Service-principal ID | Microsoft Graph `servicePrincipal.id` |
| Delegated grants | `oauth2PermissionGrant` objects; scope strings resolved to resource SP |
| Application permissions | `appRoleAssignment` objects; appRoleId resolved against resource SP appRoles |
| Environment ID | Agent 365/Power Platform environment immutable ID |
| OAuth connection reference | Power Platform connection-reference logical name and immutable ID, or Agent/Copilot OAuth vault reference returned by registration |
| MCP registration ID | Agent 365 MCP registration immutable ID, not the MCP server display name |
| MCP URL | Canonical URL returned by registration; do not reconstruct when a returned URL exists |

Correlate using appId, object IDs, environment IDs, creator/owner, redirect URI, connector ID, and registration relationships. Display names are supporting evidence only.
