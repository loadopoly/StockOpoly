# Authoritative source registry

| Information requested | Primary authoritative source | Required object or operation | Supporting sources |
|---|---|---|---|
| Work IQ registration | Microsoft 365 / Agent 365 administration service | tenant registration, enablement, license and association state | deployment records, support fulfillment |
| Agent 365 environment ID | Agent 365 administration, then Power Platform environment API | environment immutable ID and display name | solution export, deployment output |
| Agent ID and ownership | Agent 365 administration | agent inventory/detail | declarative-agent manifest |
| MCP registration ID | Agent 365 MCP registry | server registration object | pipeline output, local MCP config |
| MCP canonical URL | Agent 365 MCP registry | registration endpoint/canonical URL | `mcp_config.json` |
| MCP approval/enabled state | Agent 365 and unified agent/app administration | approval, availability, enabled status | security/change requests |
| MCP runtime health | live MCP endpoint or stdio process | initialize, tools/list, read-only smoke test | verification logs |
| Entra client ID | Microsoft Graph applications API | `application.appId` | deployment output |
| Entra application object ID | Microsoft Graph applications API | `application.id` | none |
| Service-principal ID | Microsoft Graph service principals API | `servicePrincipal.id` | none |
| Application owners | Microsoft Graph owners relationship | application and service-principal owners | registration request |
| Delegated grants | Microsoft Graph `oauth2PermissionGrants` | clientId, resourceId, scopes, consentType, principalId | consent record |
| Application grants | Microsoft Graph `appRoleAssignments` | principalId, resourceId, appRoleId | consent record |
| Permission names | Resource service principal | resolve scope/appRole GUIDs to values | manifest requested permissions |
| OAuth vault reference | Copilot/Agent deployment connection and Power Platform | OAuth reference/connection binding | plugin manifest placeholder |
| Power Platform connection reference | Power Platform solution/Dataverse | logical name, immutable ID, connector and connection bindings | solution XML/JSON |
| Connection authentication and status | Power Platform connections API | auth type, owner, status | deployment logs |
| DeepWork local definitions | DeepWork repository | `mcp_config.json`, `ai-plugin.json`, agent manifests | synced OneDrive/SharePoint copy |
| Security approval | ServiceNow/Jira approval workflow | approved request/change and scope review | email/chat records |
