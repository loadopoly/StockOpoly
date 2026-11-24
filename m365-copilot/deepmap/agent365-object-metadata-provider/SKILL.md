---
name: agent365-object-metadata-provider
description: return read-only metadata for the actual microsoft entra, agent 365, work iq, power platform connection-reference, and mcp registration objects needed to replace deepwork placeholders. use when users need concrete object ids, names, urls, authentication metadata, grants, consent state, owners, and health without remediation, registration, or configuration changes.
---
# Agent 365 Object Metadata Provider

## Purpose
Provide metadata for actual tenant objects so callers can fill missing DeepWork entries. This skill is strictly read-only. It must retrieve existing objects, correlate them, and return a compact fill-in map. It must not create, register, grant, consent, update, or delete anything.

Read [references/object-schema.md](references/object-schema.md) and [references/lookup-order.md](references/lookup-order.md) before retrieval. Format results with [references/output-template.md](references/output-template.md).

## Input anchors
Accept any combination of:
- application or agent display name;
- known client ID, object ID, or service-principal ID;
- owner;
- redirect URI or identifier URI;
- Agent 365 environment name;
- MCP server name or URL;
- Power Platform solution, connector, connection, or connection-reference name;
- DeepWork namespace and manifest placeholders.

If no anchors are supplied, use these DeepWork anchors:
`deepwork_moe`, `DeepWork`, `mcp_TeamsServer`, `mcp_CalendarTools`, `mcp_ODSPRemoteServer`, `OAuthPluginVault`, `analyst-lead-handoff-artifacts`, and the exact manifest URLs/placeholders.

## Retrieval procedure

### A. Inspect configuration for anchors
Read DeepWork `mcp_config.json`, `ai-plugin.json`, declarative-agent manifests, Power Platform solution exports, and deployment output. Extract names, URLs, owners, redirect URIs, identifier URIs, logical names, and placeholders. Configuration is an anchor, not authority.

### B. Agent 365 and Work IQ objects
Using the Agent 365 administration connector:
1. Enumerate every environment visible to the caller.
2. Retrieve environment metadata: ID, display name, tenant association, region/type when returned, lifecycle state, and timestamps.
3. Enumerate agents and registered MCP servers within candidate environments.
4. Retrieve each MCP registration's immutable ID, display/server name, canonical URL, auth type, enabled/approval state, owner, created/modified times, and health fields.
5. Retrieve Work IQ registration and enablement metadata when exposed.

### C. Entra objects
Using Microsoft Graph/Entra administration tools:
1. Find applications by `appId`, exact display name, identifier URI, redirect URI, or owner.
2. Return `application.id`, `application.appId`, display name, sign-in audience, publisher, owners, identifier URIs, redirect URIs, required-resource-access metadata, and credential metadata excluding secrets.
3. Find service principals by `appId`; return `servicePrincipal.id`, display name, service-principal type, account-enabled state, owners, tags, and assignment-required state.
4. Return delegated grants from `oauth2PermissionGrants`.
5. Return application grants from the client service principal's `appRoleAssignments`.
6. Resolve every resource ID and scope/app-role GUID to resource and permission names.

### D. Power Platform connection objects
Using Power Platform/Dataverse administration tools:
1. Enumerate visible environments and inspect candidate managed and unmanaged solutions.
2. Return environment ID/name, Dataverse organization ID/URL when applicable, solution ID/version, custom connector ID, connection ID, and connection-reference logical name and immutable ID.
3. Return connector binding, owner, authentication type, connection status, created/modified times, and OAuth/vault reference metadata when exposed.

### E. Runtime metadata
For every returned MCP object, perform only read-only checks:
- endpoint/transport validity;
- MCP `initialize`;
- `tools/list`;
- one non-mutating smoke test when permitted.
Return status, tested time, latency if provided, and sanitized error category. Never return bearer tokens or credentials.

## Matching and ambiguity
- Join application to service principal by `appId`.
- Join grants by client and resource service-principal IDs.
- Join connection references to connection and connector IDs.
- Join MCP registrations by environment ID plus immutable registration ID.
- A display-name-only match requires at least one additional anchor.
- If multiple objects remain, return all candidates with discriminators. Never select silently.

## Completeness rule
For every requested metadata field return exactly one of:
- verified value;
- `not registered`, only after complete authoritative enumeration;
- `permission blocked` plus required read role/scope;
- `connector unavailable`;
- `not applicable`;
- `ambiguous`, with candidate objects.

Do not use file search absence as proof that an object is absent.

## Prohibitions
- No object creation or registration.
- No consent or permission modification.
- No secret, token, authorization code, private key, or password output.
- No invented GUIDs or reconstructed canonical URLs.
- No mutation of DeepWork manifests.

## Output
Return:
1. a `Fill-in values` block containing only verified values suitable for placeholder replacement;
2. an `Object metadata` table containing all fields in the object schema;
3. an `Unresolved fields` list with precise blockers;
4. provenance and retrieval timestamps.
