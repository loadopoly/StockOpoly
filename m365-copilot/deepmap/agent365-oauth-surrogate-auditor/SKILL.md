---
name: agent365-oauth-surrogate-auditor
description: generate non-credential oauth-provisioning surrogate records from propagation-object metadata and use them to audit missing work iq registration, agent 365 environment ids, oauth vault references, and mcp registration ids. use for evidence-backed gap analysis, administrative fulfillment, and later reconciliation to real tenant objects without fabricating ids or claiming provisioning.
---
# Agent 365 OAuth Surrogate Auditor

## Purpose
Transform propagation-object metadata into **non-executable provisioning surrogates** for four missing control-plane objects:
1. Work IQ registration.
2. Agent 365 environment.
3. OAuth vault or Power Platform connection reference.
4. MCP server registrations.

The surrogate is an audit and fulfillment artifact. It is not a credential, tenant object, token, consent grant, or proof that provisioning occurred. Real IDs may be populated only from authoritative platform responses.

Compose with:
- `agent365-object-metadata-provider` to detect actual objects;
- `agent365-oauth-propagation-surrogate` to normalize propagation metadata;
- `oauth-surrogate-credential-detector` to block credential-bearing or evidentially invalid artifacts;
- `agent365-proposal-to-object-provisioner` only after approval to create missing real objects.

Read [references/surrogate-schema.md](references/surrogate-schema.md), [references/audit-rules.md](references/audit-rules.md), and [references/output-contract.md](references/output-contract.md).

## Workflow
1. Ingest a propagation bundle and optional actual-object metadata.
2. Run the credential detector. Stop and quarantine on credential-bearing, cross-tenant, or invalid-identity findings.
3. Normalize the desired objects into four surrogate types.
4. Query authoritative sources through available connectors:
   - Microsoft 365/Agent 365 administration for Work IQ;
   - Agent 365/Power Platform administration for environment metadata;
   - Power Platform/Copilot deployment records for OAuth vault and connection references;
   - Agent 365 MCP registry for registration objects and canonical URLs.
5. Reconcile each surrogate against actual objects using immutable IDs and multiple anchors.
6. Classify each as `verified-existing`, `not-registered`, `permission-blocked`, `connector-unavailable`, `ambiguous`, or `proposed-only`.
7. Generate an administrative fulfillment surrogate for every object that is not verified-existing.
8. Produce a fill-in map containing only authoritative returned values.
9. Pass unresolved create operations to the provisioner only after explicit approval. Re-read every created object before updating the audit.

## Surrogate types
### WorkIQRegistrationSurrogate
Contains tenant, desired enablement state, agent/environment association, entitlement prerequisites, owners, evidence query, and fields that fulfillment must return.

### Agent365EnvironmentSurrogate
Contains tenant, desired name/type/region, Power Platform association, owners, workload bindings, and required returned environment metadata.

### OAuthVaultReferenceSurrogate
Contains environment, provider, connector, connection-reference logical name, authentication type, intended client/resource relationship, requested scopes or app roles, owner, secret-store reference name, and required returned IDs. Never contains credentials.

### MCPRegistrationSurrogate
Contains environment, logical/server name, expected transport, proposed endpoint, authentication type, expected tools, OAuth audience/scopes, owners, approval requirements, and required registry-returned metadata.

## Mandatory controls
- Prefix surrogate IDs with `surr-`; never place them in tenant-ID fields.
- Mark surrogate state `proposed-only` until authoritative reconciliation succeeds.
- Do not infer canonical MCP URLs.
- Do not mark consent granted without grant or assignment evidence.
- Do not mark health healthy without initialize, tools/list, and smoke-test evidence.
- Keep each authorization relationship within one tenant.
- Delegated grants require client SP, resource SP, scopes, and consent type.
- Application grants require client principal, resource SP, appRoleId, and resolved role value.
- Never embed tokens, secrets, passwords, cookies, authorization codes, assertions, or private keys.

## Audit targets
For each target, perform complete authoritative enumeration when possible.

### Work IQ registration
Return registration state, enabled state, tenant association, licensing/entitlement state, environment association, owners, timestamps, and evidence. If unavailable, generate a tenant-enablement fulfillment surrogate.

### Agent 365 environment
Return immutable environment ID, display name, tenant ID, type, region, lifecycle state, Power Platform/Dataverse association, owners, and timestamps. If absent, generate an environment-provisioning surrogate.

### OAuth vault reference
Return OAuth/vault reference ID, connection-reference ID/logical name, connection and connector IDs, environment, provider, auth type, owner, status, consent evidence, and timestamps. If absent, generate a connection-provisioning surrogate.

### MCP registrations
Return one object per server: immutable registration ID, environment ID, registered server name, canonical URL, transport, auth type, enabled/approval state, owner, timestamps, expected tools, and health evidence. If absent, generate one registry-provisioning surrogate per server.

## Output
Use [references/output-contract.md](references/output-contract.md). Run `scripts/build_audit_surrogates.py` for deterministic bundle generation.
