---
name: deepwork-system-dynamics-provisioning-simulator
description: generate executable but non-credentialed provisioning surrogates and run them in a local dry-run simulator against deepwork system-dynamics maps such as DEEPWORK_COMPLETED_MAP.md. use to validate object dependencies, ids, routes, state transitions, governance gates, oauth bindings, mcp registrations, copy operations, and health evidence without modifying tenant systems or using real credentials.
---
# DeepWork System Dynamics Provisioning Simulator

## Purpose
Compile a DeepWork architecture/system-dynamics map into an executable **local simulation**. Generate surrogate provisioning objects with local `sim-*` identifiers, execute their dependency graph, and compare observed state transitions with the map.

Executable means executable only in the included local simulator. Surrogates are not OAuth credentials, tenant objects, consent grants, MCP registrations, or production commands. Never send them to a token endpoint or production mutation API.

Use `oauth-surrogate-credential-detector` before simulation. Reject credential-bearing, cross-tenant, falsely verified, or evidentially invalid input.

Read [references/map-contract.md](references/map-contract.md), [references/surrogate-schema.md](references/surrogate-schema.md), [references/test-oracles.md](references/test-oracles.md), and [references/safety.md](references/safety.md).

## Workflow
1. Open the supplied Markdown system map and extract Mermaid nodes/edges, entity declarations, tables, IDs, routes, status fields, and governance controls.
2. Normalize map concepts into `tenant`, `source`, `drive`, `folder`, `route`, `asyncOperation`, `localProcess`, `mcpServer`, `agent`, `oauthBinding`, `governanceGate`, and `verification` objects.
3. Generate local surrogate IDs prefixed `sim-`. Preserve actual non-secret SharePoint drive/folder IDs as reference metadata, never reinterpret `sim-*` as real object IDs.
4. Build a dependency DAG and fail on missing parents, cycles, duplicate immutable references, cross-tenant merges, or impossible transitions.
5. Execute the DAG in dry-run mode. Each operation must declare preconditions, effects, rollback, evidence emitted, and expected downstream feedback.
6. Compare results against map-specific test oracles.
7. Emit a simulation trace, unmet dependencies, reinforcing/balancing loops, bottlenecks, governance decisions, and recommended production operations.
8. Never claim a production object exists or was provisioned because a surrogate passed simulation.

## DeepWork map profile
For `DEEPWORK_COMPLETED_MAP.md`, validate these map anchors:
- 6 upstream SharePoint/OneDrive domains, 10 source locations, 4 mapped drives, 3 destination folder nodes.
- Destination library and parent-child chain: Copilot -> Analyst Lead Handoff Artifacts -> ERP.
- 24 URL-copy routes and 8 DriveItem-copy routes.
- Async operation states `queued -> inProgress -> completed` with verbatim operation tokens.
- Local `deepwork-sharepoint-moe` and `desktop-commander` MCP processes.
- 6-expert sparse MoE and governance decisions `allow | ask | deny`.
- Copilot Studio/HubCore and M365 Copilot BizChat/Work IQ publication layer.
- Verification through smoke tests, repository verification, and audit logging.

Counts are assertions from the map, not inferred tenant inventory. Report any mismatch.

## Surrogate operations
Supported simulated operations:
- `detect-object`
- `provision-environment`
- `register-work-iq`
- `create-oauth-binding`
- `register-mcp`
- `bind-agent-tool`
- `copy-url-artifact`
- `copy-drive-item`
- `poll-operation`
- `sync-local`
- `forge-tool`
- `governance-check`
- `verify-runtime`
- `publish-artifact`

No operation may invoke network access, token endpoints, admin APIs, PowerShell, or tenant mutation tools.

## State model
Objects transition through:
`proposed -> detected|missing -> simulated-created -> simulated-bound -> simulated-verified|simulated-failed`.

Async copy operations transition:
`queued -> inProgress -> completed|failed`.

OAuth/MCP objects cannot reach `simulated-verified` unless all relationship evidence is present. Runtime health requires simulated initialize, tools/list, and smoke-test events.

## System-dynamics analysis
Track stocks:
- registered objects;
- authenticated bindings;
- queued/in-progress/completed copies;
- synchronized artifacts;
- verified tools;
- unresolved blockers.

Track flows:
- registration, binding, copy initiation, completion, synchronization, verification, publication, and rollback.

Identify loops:
- reinforcing: successful verification increases reusable tools and future throughput;
- balancing: governance failures, permission gaps, and endpoint failures reduce propagation;
- delay: async copy polling, OneDrive synchronization, approval, and consent.

## Output
Return:
1. compiled surrogate bundle;
2. executable simulation plan;
3. trace and final state;
4. map-conformance report;
5. blocked/unsupported production operations;
6. production handoff containing only required operations, never simulated IDs as real IDs.

Use `scripts/compile_and_simulate.py MAP -o REPORT --bundle BUNDLE`.
