---
name: agent365-missing-id-retriever
description: retrieve and report the authoritative tenant values missing from agent 365 and deepwork configurations, including work iq registration, agent 365 environment ids, oauth vault or power platform connection-reference ids, mcp registration ids and urls, entra application/client ids, application object ids, service-principal ids, authentication types, delegated grants, app-role grants, consent state, and live connection health. use for complete evidence-backed connection inventories and gap escalation.
---
# Agent 365 Missing ID Retriever

## Objective
Return actual tenant values, not setup advice. Search every authoritative connected source, correlate immutable identifiers, test health, and distinguish absent objects from objects that the caller cannot see.

This skill is read-only. Compose with `entra-agent365-connection-auditor` only when the user asks to change configuration.

Read:
- [references/source-map.md](references/source-map.md) before retrieval.
- [references/graph-queries.md](references/graph-queries.md) when Microsoft Graph or Entra tools are available.
- [references/output-contract.md](references/output-contract.md) before answering.
- [references/hd-supply-routing.md](references/hd-supply-routing.md) when tenant APIs are unavailable.

## Required retrieval sequence

### 1. Establish the candidate set
Inspect DeepWork and agent manifests for exact names and anchors:
- `mcp_config.json`, `ai-plugin.json`, declarative-agent manifests, Power Platform solution XML/JSON, environment variables, `.agents/plugins`, and verification logs.
- Capture app display names, namespace, redirect URIs, identifier URIs, MCP server names, endpoint hosts, connector IDs, connection-reference logical names, environment names, owners, and placeholders.
- Treat `<YOUR_ENV_ID>`, `<YOUR_ENTRA_OAUTH_REFERENCE_ID>`, `${TOKEN}`, and reconstructed URLs as placeholders, never findings.

### 2. Query Agent 365 and Work IQ
Use the Agent 365 administration connector first. Enumerate all visible environments and agents, then inspect matching resources. Retrieve:
- Work IQ registration/enablement state and tenant association;
- Agent 365 environment display name and immutable environment ID;
- agent ID, tool inventory, ownership, approval state, and policy state;
- MCP registration ID, server name, canonical URL, auth type, approval, enabled state, last health result, and last test time.

Do not stop at name search. Enumerate environments when exact lookup returns zero.

### 3. Query Power Platform and Copilot Studio
Enumerate environments visible to the caller. For each candidate environment, retrieve:
- environment ID, type, region, Dataverse organization ID/URL, and lifecycle state;
- solution ID/version containing the agent or connector;
- custom connector ID and connection ID;
- connection-reference logical name, display name, immutable ID, connector binding, owner, auth type, and status;
- OAuth vault/reference identifier returned by the deployment or connection record.

Search both unmanaged and managed solutions. Resolve references by immutable connector and connection IDs, not display name alone.

### 4. Query Microsoft Entra through Microsoft Graph
Find candidates using exact app ID when known, then display name, redirect URI, identifier URI, owners, and service-principal tags. Retrieve and correlate:
- `application.appId` as client ID;
- `application.id` as application object ID;
- `servicePrincipal.id` as enterprise application/service-principal ID;
- tenant ID when visible;
- owners, publisher, sign-in audience, redirect URIs, credential key IDs/types/expiry only;
- delegated grants from `oauth2PermissionGrants`;
- application grants from `appRoleAssignments`;
- permission names resolved against the resource service principal's scopes/app roles;
- admin-consent state and consent type.

Never output secret values, certificate private material, access tokens, refresh tokens, or password credentials.

### 5. Inspect deployment and support evidence
Search Microsoft 365 files, chats, email, tickets, and deployment pipelines using exact display names, URLs, ticket IDs, owners, and placeholders. Use this as supporting evidence, never as the authoritative source for a tenant ID unless the record contains a returned immutable identifier.

At HD Supply, inspect the approved app-registration and Power Platform support routes when direct APIs are unavailable. Look for linked ServiceNow/Jira records and deployment output. Do not expose unrelated ticket data.

### 6. Test connection health
For every local or remote MCP definition:
1. Validate URL or stdio command syntax.
2. Test DNS/TLS for remote endpoints or process launch for stdio.
3. Validate OAuth/vault binding without logging tokens.
4. Send MCP `initialize`.
5. Send `tools/list` and compare expected tools.
6. Execute one non-mutating smoke test.

Classify health:
- `healthy`: initialize, tools/list, and smoke test succeed.
- `degraded`: initializes but discovery or smoke test partially fails.
- `configured-not-tested`: definition exists but runtime probe is unavailable.
- `auth-failed`: token acquisition or authorization fails.
- `unreachable`: DNS, TLS, endpoint, or process launch fails.
- `placeholder`: required endpoint or identifier is unresolved.

### 7. Completeness gate
The report is incomplete until each requested field has one of:
- a verified value plus authoritative evidence and retrieval time;
- `not registered`, proved by complete enumeration in the authoritative scope;
- `permission blocked`, with the failed operation and required read role/scope;
- `connector unavailable`, naming the missing connector;
- `not applicable`, with reason.

Never use `not found` when only a file search was performed.

## Correlation rules
- Join `application.appId` to `servicePrincipal.appId`.
- Join delegated grants by `clientId` and `resourceId` to service principals.
- Join app-role assignments by principal/resource IDs and resolve `appRoleId` to friendly names.
- Join Power Platform connection references to connection and connector IDs.
- Join Agent 365 MCP registrations to environment ID and canonical server URL.
- Require at least two anchors when matching only by a mutable display name.

Use `scripts/merge_inventory.py` to merge exported JSON from multiple connectors and identify conflicts/placeholders.

## Output behavior
Follow [references/output-contract.md](references/output-contract.md). Include all requested fields even when unavailable. Show provenance per field and a timestamp. Separate authoritative values from repository/configuration values. Report conflicting values rather than selecting silently.

If access is blocked, produce an exact evidence request containing the object names, required fields, read-only permission/role, and approved support route. Do not claim the skill itself grants tenant access.
