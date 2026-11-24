---
name: agent365-proposal-to-object-provisioner
description: convert proposed agent 365, work iq, entra, power platform oauth, and mcp metadata into detection of matching real tenant objects and controlled generation of missing objects. use when copilot must reconcile a proposed object model with actual objects, produce a create-reuse-conflict plan, obtain approvals, provision authorized objects, capture returned ids, and verify end-to-end health.
---
# Agent 365 Proposal-to-Object Provisioner

## Purpose
Turn a proposal or desired metadata model into a verified tenant object graph. Detect and reuse matching objects first. Generate only genuinely missing objects, only through available authorized administrative tools, and only after explicit confirmation of the exact mutations.

This skill composes with `agent365-object-metadata-provider` for discovery. It does not manufacture GUIDs. IDs are captured only from successful platform responses.

Read:
1. [references/proposal-schema.md](references/proposal-schema.md)
2. [references/matching-policy.md](references/matching-policy.md)
3. [references/provisioning-dag.md](references/provisioning-dag.md)
4. [references/permissions-and-approvals.md](references/permissions-and-approvals.md)
5. [references/output-contract.md](references/output-contract.md)

## Phase 1: Normalize proposal
Accept prose, JSON, YAML, manifests, or metadata-provider output. Normalize into the proposal schema. Separate:
- desired immutable relationships;
- mutable configuration;
- requested permissions;
- environment and ownership targets;
- endpoint and authentication requirements;
- acceptance tests.

Reject secrets in the proposal. Replace them with secret-store references.

## Phase 2: Detect actual objects
Invoke the object metadata provider and authoritative admin connectors. Enumerate candidate Agent 365 environments, Work IQ state, Entra applications and service principals, Power Platform environments/connections/references, and MCP registrations.

Construct a correlation graph:
`tenant -> environment -> agent -> MCP registration -> OAuth/connection reference -> Entra service principal -> Entra application -> permission grants`.

For every proposed object classify:
- `reuse-exact`: immutable identifiers or multiple anchors prove an exact match;
- `reuse-compatible`: existing object can satisfy the proposal through separately approved mutable configuration;
- `create-required`: complete authoritative enumeration proves no suitable object exists;
- `conflict`: multiple or incompatible objects exist;
- `permission-blocked`: detection cannot be completed;
- `connector-unavailable`: authoritative system is unreachable.

Never create while detection is incomplete or ambiguous.

## Phase 3: Produce mutation proposal
Return a deterministic change set with one operation per object:
- operation ID and dependency IDs;
- action: reuse, create, bind, grant, register, update-manifest, or verify;
- target tenant/environment;
- exact display name and immutable anchors;
- requested roles/scopes and grant type;
- owner(s);
- expected API/tool;
- expected returned identifiers;
- risk, rollback, and acceptance test.

Require explicit confirmation for each consequential group: Entra creation, permission consent, Power Platform connection creation, Agent 365/Work IQ enablement, MCP registration, and manifest update.

## Phase 4: Generate authorized objects
Execute only through discovered mutation tools whose schemas explicitly support the operation.

Follow this dependency order:
1. Confirm tenant, licensing, Agent 365 and Work IQ eligibility.
2. Select or create target Agent 365/Power Platform environment.
3. Reuse or create Entra application.
4. Ensure corresponding service principal exists.
5. Assign owners.
6. Apply only approved delegated scopes and application roles; obtain admin consent where required.
7. Create OAuth connection and connection-reference/vault binding using the approved credential store.
8. Register MCP servers in Agent 365 and capture registration IDs and canonical URLs.
9. Bind registrations to the agent/environment.
10. Update DeepWork manifests with returned non-secret values, preserving backups.
11. Run end-to-end verification.

If no mutation tool is available, create an exact administrative fulfillment package instead of claiming provisioning. Include proposal JSON, object names, owners, redirect URIs, requested permissions, target environment, and required returned metadata.

## Phase 5: Verify
Re-query every created or reused object from its authoritative source. Verify:
- returned object exists and IDs correlate;
- application and service principal share `appId`;
- grants resolve to intended permission names and grant types;
- connection reference binds to the intended connector and connection;
- MCP registration belongs to the intended environment;
- endpoint is canonical and authentication type matches proposal;
- MCP `initialize`, `tools/list`, and one read-only smoke test succeed;
- no placeholders remain in active manifests;
- repository verification succeeds.

Health is `healthy` only after runtime checks succeed.

## Safety and idempotency
- Detect before create and re-detect immediately before mutation.
- Use idempotency keys or stable external identifiers where supported.
- Never create duplicates solely because display-name lookup failed.
- Never broaden requested permissions automatically.
- Never output or persist secrets, access tokens, refresh tokens, authorization codes, client-secret values, or private keys.
- Never delete or replace an existing object without a separate explicit request and dependency analysis.
- Back up manifests and use atomic updates.
- Stop on conflicts, partial failures, stale ETags, consent denial, or tenant mismatch.

## Final output
Follow the output contract. Return actual created/reused objects, returned IDs, grants, connection references, registry IDs, canonical URLs, health, and evidence. Clearly distinguish completed operations from pending approvals or unsupported mutations.
