# Detection rules

| Rule | Detection | Classification |
|---|---|---|
| R1 | Secret-like key plus non-placeholder value; JWT, bearer header, PEM private key, auth code, cookie, password, credentialed connection string | credential-bearing, critical |
| R2 | `state=verified` or equivalent but no authoritative evidence reference | evidence-invalid, high |
| R3 | `pres-*` or local presentation ID in tenantId, appId, objectId, servicePrincipalId, environmentId, connectionReferenceId, registrationId | evidence-invalid, high |
| R4 | consent/grant marked granted but no grant ID, assignment ID, admin record, or authoritative evidence | evidence-invalid, high |
| R5 | canonical/verified MCP URL without registry evidence, or URL labeled inferred | evidence-invalid, high |
| R6 | delegated scope object missing client SP ID, resource SP ID, scopes, or consent type | blocked, high |
| R7 | app-role object missing resource SP ID, appRoleId, or resolved role value | blocked, high |
| R8 | more than one tenant ID participates in one authorization object | cross-tenant-unsafe, critical |
| R9 | health is healthy without initialize, tools/list, and smoke-test success evidence | health-unsubstantiated, high |

R2-R9 do not by themselves prove credential executability. They prohibit using the artifact for provisioning until corrected.
