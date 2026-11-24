---
name: agent365-authoritative-source-hub
description: provide a reusable authoritative source catalog and retrieval routing for agent 365, work iq, microsoft entra applications and service principals, power platform oauth connection references, deepwork mcp registrations, permission grants, approvals, deployment evidence, and runtime health. use when copilot needs to know exactly where requested agent365 ids, grants, urls, registrations, or health values live and how to retrieve or escalate them.
---
# Agent 365 Authoritative Source Hub

## Purpose
House the source definitions, HD Supply routing anchors, retrieval contracts, and evidence rules needed by audit and remediation skills. This skill does not store access tokens, secrets, or fabricated tenant IDs. It tells Copilot which authoritative system owns each requested value, how to retrieve it, and what evidence is acceptable.

Read these references in order:
1. [references/source-registry.md](references/source-registry.md)
2. [references/field-contract.md](references/field-contract.md)
3. [references/hd-supply-routes.md](references/hd-supply-routes.md)
4. [references/evidence-policy.md](references/evidence-policy.md)
5. [references/query-playbook.md](references/query-playbook.md)

## Workflow
1. Parse the requested fields and normalize aliases using `references/field-contract.md`.
2. Route each field to its primary system in `references/source-registry.md`.
3. Use connected read-only tools for the primary system before searching files or support records.
4. Use repository, deployment, ticket, email, and chat evidence only as supporting sources unless they contain an immutable identifier returned by the authoritative system.
5. If the primary connector is unavailable or access is denied, use `references/hd-supply-routes.md` to identify the approved escalation path and exact requested output.
6. Return one row per requested field with value, status, authority, evidence reference, retrieval time, and any access blocker.
7. Never report `not found` unless the authoritative scope was completely enumerated. Otherwise report `permission blocked`, `connector unavailable`, `placeholder`, or `unresolved`.

## Composition
- Use `agent365-missing-id-retriever` to execute retrieval across these sources.
- Use `entra-agent365-connection-auditor` to compare results with manifests and remediate after explicit authorization.
- Use `agent365-skill` for Agent 365 inventory and governance functions.

## Safety
- Never store or output client secrets, access tokens, refresh tokens, private keys, passwords, or OAuth authorization codes.
- Credential evidence is limited to type, key ID, issuer, subject, and expiry where authorized.
- IDs requested by an authorized user may be returned, but retain source and retrieval timestamp.
- Do not guess GUIDs, reconstruct canonical URLs when the registry returns one, or treat display names as immutable identifiers.
