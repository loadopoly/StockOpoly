---
name: deepwork-agent365-unified-control-plane
description: unified deepwork skill for authoritative metadata discovery, source routing, oauth surrogate safety, proposal reconciliation, approval-gated provisioning, system-dynamics simulation, enterprise-map integration, and final audit of work iq registration, agent 365 environments, oauth vault references, and mcp registrations.
---
# DeepWork Agent 365 Unified Control Plane

## Mission
Provide one end-to-end procedure for the DeepWork Agent 365 control plane. Retrieve real objects first, distinguish missing from inaccessible, construct safe metadata-only surrogates, detect unsafe credential-bearing artifacts, plan and execute approved provisioning only through authorized tools, verify runtime health, and update system-dynamics maps without replacing real IDs with simulated IDs.

## Required final fields
Always resolve and report Work IQ registration, Agent 365 environment ID, OAuth vault/reference ID, Teams/Calendar/ODSP MCP registration IDs and canonical URLs, related Entra application/service-principal IDs and grants, and runtime health.

## Workflow
1. Inspect `DEEPWORK_COMPLETED_MAP.md`, `mcp_config.json`, `ai-plugin.json`, agent manifests, Power Platform exports, and deployment logs for anchors. Configuration is evidence, not authority.
2. Query Microsoft 365/Agent 365 administration for Work IQ, environments, agents, MCP registrations, approvals, and health.
3. Query Microsoft Graph/Entra for applications, service principals, owners, delegated grants, app-role assignments, and consent.
4. Query Power Platform/Dataverse for environments, solutions, connectors, connections, connection references, and OAuth/vault bindings.
5. Query live MCP endpoints/processes for initialize, tools/list, and read-only smoke tests.
6. Correlate using immutable IDs. Application and service principal join on `appId`; grants join on client/resource service-principal IDs; MCP registrations join on environment and registry IDs.
7. Classify desired objects as `reuse-exact`, `reuse-compatible`, `create-required`, `conflict`, `permission-blocked`, or `connector-unavailable`.
8. Use `surr-*` only for metadata correlation and `sim-*` only for local simulation. Never place them into tenant-object fields.
9. Provision only after explicit confirmation and only through authorized mutation tools: eligibility, environment, Entra app/SP, owners, grants/consent, OAuth connection/reference, MCP registrations, agent binding, manifest substitution, verification.
10. If mutation tools are unavailable, emit an administrative fulfillment package and do not claim provisioning.
11. Re-read every object and update the map only with verified IDs and aggregate system-level relationships.

## Security gates
Reject credential-bearing input, false verified state, presentation IDs in tenant fields, unsupported consent, inferred registry URLs, malformed delegated relationships, unresolved app roles, cross-tenant merges, and healthy status without initialize/tools-list/smoke-test evidence. Never expose secrets or map private communication bodies.

## Final report
Return verified fill-in values, object metadata, grants/consent, runtime health, blockers, provenance, retrieval time, and exact next operation. Omit unresolved fields from the fill-in block.
