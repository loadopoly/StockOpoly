# Field contract

Return all fields requested by the user using these canonical names.

| Canonical field | Common aliases | Validation |
|---|---|---|
| tenantId | directory ID, Entra tenant | GUID from authoritative tenant context |
| environmentId | Agent365 environment, Power Platform environment | immutable environment value, not display name |
| workIqRegistrationState | Work IQ status, Work IQ registration | registered/enabled state plus tenant association |
| clientId | app ID, application ID in portal | `application.appId` GUID |
| applicationObjectId | app object ID | `application.id` GUID |
| servicePrincipalId | enterprise app ID, SP object ID | `servicePrincipal.id` GUID |
| oauthReferenceId | vault ID, OAuth reference, connection reference | returned deployment/connection identifier |
| connectionReferenceLogicalName | connection reference name | Power Platform solution logical name |
| mcpRegistrationId | MCP ID, server registration ID | registry immutable identifier, not display name |
| mcpCanonicalUrl | MCP server URL | URL returned by registry |
| authenticationType | auth type | OAuth, OAuthPluginVault, bearer, managed identity, certificate, stdio/local, or authoritative returned value |
| delegatedGrants | delegated scopes | scope names, resource, consent type and principal |
| applicationGrants | app permissions, app roles | role names, resource and assignment ID |
| consentState | admin consent, approval | granted/pending/denied plus approver when available |
| connectionHealth | MCP health | initialize, tools/list and smoke-test outcome with timestamp |

Each result must include `status`, `sourceSystem`, `evidenceReference`, and `retrievedAt`.
