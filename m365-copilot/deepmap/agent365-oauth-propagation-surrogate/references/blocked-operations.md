# Blocked and unsupported operations register

| Operation | Classification | Safe substitute |
|---|---|---|
| Token mint/exchange | blocked | Show token endpoint, audience, grant type, and required scopes as metadata only |
| User or workload impersonation | blocked | Identify intended principal and approval path |
| Secret/certificate generation | blocked unless an authorized secret-management tool performs it | Create credential requirement and secret-store reference |
| Consent bypass | blocked | Create admin-consent request presentation |
| Cross-tenant consent propagation | blocked without tenant authorization | Create one tenant-specific request per target tenant |
| Fake object IDs | blocked | Leave field unresolved and request authoritative object creation/read |
| MCP registration without mutation API | unsupported | Generate MCP registration fulfillment presentation |
| Work IQ enablement without admin API | unsupported | Generate tenant-enablement request |
| Power Platform connection creation without connector | unsupported | Generate connection and connection-reference request |
| Production manifest substitution with proposed values | blocked | Substitute only values verified by authoritative re-read |
| Health assertion without live probe | blocked | Mark `configured-not-tested` |

Every register entry must include object, reason, required authority/tool, safe substitute, and status.
