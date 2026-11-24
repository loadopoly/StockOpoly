# Authoritative source map

| Field | Primary source | Supporting source |
|---|---|---|
| Work IQ registration | Agent 365/Microsoft 365 admin service | license and deployment records |
| Agent 365 environment ID | Agent 365 admin or Power Platform environment API | solution/deployment output |
| OAuth vault/reference ID | Copilot/Agent deployment connection record or Power Platform connection reference | plugin manifest |
| MCP registration ID | Agent 365 MCP registry | pipeline registration output |
| MCP canonical URL | Agent 365 MCP registry | local `mcp_config.json` |
| Client ID | Microsoft Graph `application.appId` | deployment output |
| Application object ID | Microsoft Graph `application.id` | none |
| Service-principal ID | Microsoft Graph `servicePrincipal.id` | none |
| Delegated grants | Microsoft Graph `oauth2PermissionGrants` | consent records |
| Application grants | Microsoft Graph `servicePrincipals/{id}/appRoleAssignments` | consent records |
| Connection reference | Power Platform connection-reference/solution records | solution files |
| Health | live MCP initialize/tools/list/smoke test | verification logs |

A configuration placeholder is never authoritative. A support ticket proves workflow state, not the final tenant object, unless fulfillment returned the immutable ID.
