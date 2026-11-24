---
name: entra-agent365-connection-auditor
description: audit and remediate microsoft entra, agent 365, work iq, power platform oauth connection references, and mcp registrations for deepwork. use when copilot must discover application/client ids, service-principal ids, environment ids, oauth vault references, permission grants, mcp registration ids or urls, replace placeholders, validate least privilege, or produce a safe remediation plan and health report.
---
# Entra Agent 365 Connection Auditor

## Operating mode
Work in two phases: **audit first**, then **remediate only with explicit authorization**. Never invent IDs, reuse tokens from chat, expose secrets, or treat a manifest placeholder as a registered object.

Read [references/object-model.md](references/object-model.md) before correlating IDs. Read [references/permissions.md](references/permissions.md) before proposing or applying grants. Use [references/report-template.md](references/report-template.md) for the final result.

## Required connectors
Discover and use, when available:
1. Agent 365 administration connector for environments, Work IQ state, MCP registrations, approvals, and health.
2. Microsoft Graph/Entra administration connector for applications, service principals, delegated grants, app-role assignments, owners, and sign-in evidence.
3. Power Platform administration connector for environments, connections, custom connectors, and connection references.
4. SharePoint/OneDrive connector to read and update DeepWork manifests.
5. Desktop Commander or equivalent local execution connector to run repository validation.
6. ServiceNow knowledge/catalog connector for the organization's approved application-registration route when direct administrative mutation is unavailable.

If a required connector is absent, do not mark the object “not found” until distinguishing **not found** from **not visible due to permission/tooling**.

## Phase 1: audit
1. Locate the DeepWork repository and inspect `mcp_config.json`, `ai-plugin.json`, declarative-agent manifests, environment files, and verification scripts.
2. Collect placeholders and logical names, including `<YOUR_ENV_ID>`, `<YOUR_ENTRA_OAUTH_REFERENCE_ID>`, remote MCP host values, server names, and connection-reference names.
3. Query Agent 365 for:
   - environment ID and display name;
   - Work IQ registration/enablement;
   - MCP server registration ID, canonical URL, auth type, approval state, and health;
   - Teams, Calendar, and ODSP/SharePoint server registrations.
4. Query Entra using exact display names, known app IDs, reply URLs, identifier URIs, and service-principal tags. Return:
   - `application.id`, `application.appId`, `servicePrincipal.id`;
   - owners and credential metadata, never secret values;
   - `oauth2PermissionGrants` and `appRoleAssignments`;
   - friendly permission names resolved against each resource service principal.
5. Query Power Platform for environment ID, connection ID, connector ID, connection-reference logical name/ID, owner, status, and authentication type.
6. Correlate objects using immutable IDs. Do not correlate solely by display name.
7. Classify each requirement as `healthy`, `configured-not-verified`, `placeholder`, `missing`, `permission-blocked`, or `unavailable-connector`.

Run `scripts/normalize_audit.py` against collected JSON when deterministic normalization is useful.

## Phase 2: remediation
Before every mutation, present the exact intended change, target tenant/environment, permissions, and rollback. Obtain explicit confirmation for consequential actions.

Apply this order:
1. Confirm tenant entitlement and enablement for Agent 365 and Work IQ. If administration APIs cannot enable them, create an approved service request instead of claiming success.
2. Find or create the Entra application through the approved tenant process. Prefer an existing purpose-matched registration over duplicates.
3. Ensure its enterprise application/service principal exists.
4. Request only the minimum grants from [references/permissions.md](references/permissions.md). Require administrator consent where the tenant policy requires it.
5. Create or bind the Power Platform/OAuth vault connection and capture the returned connection-reference identifier.
6. Register each remote MCP server in Agent 365. Capture the returned registration ID and canonical URL.
7. Update DeepWork manifests by replacing placeholders with returned non-secret IDs. Never write access tokens, client secrets, certificates, or refresh tokens into repository files.
8. Run repository validation, then MCP `initialize` and `tools/list` probes. Prefer the repository's `scripts/verify_deepwork.ps1` when present.
9. Re-audit all objects and compare before/after state.

## Mutation guardrails
- Treat app creation, permission consent, connector creation, MCP registration, manifest update, and tenant enablement as separate confirmable changes.
- Never grant `Directory.ReadWrite.All`, `Application.ReadWrite.All`, or `AppRoleAssignment.ReadWrite.All` merely to perform an audit.
- Never remove an existing grant without identifying dependent workloads and obtaining explicit approval.
- Never expose credentials in output. Report credential type, key ID, and expiration only.
- Write backups before manifest changes and use atomic replacement.
- If direct mutation is unavailable, produce a ready-to-submit administrative request containing exact display name, business justification, owners, redirect URIs, requested permissions, and target environment.

## Health verification
For every MCP server, test in order:
1. URL/transport configuration.
2. DNS and TLS for remote servers, or process launch for stdio servers.
3. Token acquisition or vault binding without logging the token.
4. MCP `initialize` response.
5. `tools/list` response and expected tool presence.
6. A read-only smoke test.

Mark health `healthy` only when initialize and tool discovery succeed. A configuration file alone is `configured-not-verified`.

## Output
Return the report using [references/report-template.md](references/report-template.md). Include evidence source and timestamp for each value. Explicitly separate actual tenant IDs from placeholders. End with unresolved blockers, accountable admin role, and the next executable action.
