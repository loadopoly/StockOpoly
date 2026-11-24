# Matching policy

## Strong anchors
- Tenant ID and environment ID.
- `application.appId` and `servicePrincipal.appId`.
- Application/service-principal object IDs.
- Redirect URI plus verified publisher/owner.
- Connection-reference logical name plus solution/environment ID.
- MCP registration ID plus environment ID.
- Canonical endpoint plus owner and environment.

## Decision thresholds
- Exact immutable-ID match: `reuse-exact`.
- Display name plus two independent strong anchors: `reuse-exact`.
- Display name plus one strong anchor and compatible mutable properties: `reuse-compatible`.
- Display name only: `ambiguous`; never create automatically.
- Complete enumeration with no compatible candidate: `create-required`.

Report property-level differences for compatible or conflicting candidates.
