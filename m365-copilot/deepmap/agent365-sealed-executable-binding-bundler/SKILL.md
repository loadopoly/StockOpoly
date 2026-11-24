---
name: agent365-sealed-executable-binding-bundler
description: build sealed, non-secret executable binding descriptors that bundle verified oauth vault references, agent 365 mcp registrations, registry-returned production endpoints, and operational authorization relationships for execution only inside an approved tenant-scoped deployment runtime. use for controlled deepwork provisioning, deployment handoff, runtime binding, and audit without exporting tokens, secrets, private keys, or credential values.
---
# Agent 365 Sealed Executable Binding Bundler

## Purpose
Generate a machine-readable deployment descriptor that an approved runtime can execute by resolving existing vault and connection references just in time. The descriptor may contain verified production IDs and endpoints, but never credential values.

Executable means consumable only by an authorized deployment/runtime adapter. It does not itself mint tokens, bypass consent, or expose credentials.

## Required inputs
Require authoritative tenant/environment IDs, Entra client and service-principal IDs, resource service-principal and audience, enabled vault/connection-reference ID, grant evidence, MCP registration ID, registry-returned endpoint, auth type, approval reference, approved runtime identity, expiry, expected tools, and health gates.

If any required field is proposed, inferred, ambiguous, `surr-*`, `sim-*`, or placeholder-valued, do not emit an executable bundle. Emit a blocked report.

## Generation
1. Dereference binding metadata with the OAuth vault-binding dereferencer.
2. Scan with the credential detector and reject credential-bearing input.
3. Re-read MCP registration and canonical endpoint from Agent 365.
4. Re-read Entra client/resource relationships and grants.
5. Validate tenant, environment, audience, endpoint, runtime identity, approval, and expiry.
6. Build the schema in `references/bundle-schema.md`.
7. Canonicalize and SHA-256 hash the descriptor.
8. Require an approved detached signature/approval reference.
9. Default validity to 15 minutes; maximum 60 minutes absent policy exception.

## Execution
Execute only through an authorized runtime tool that explicitly supports the requested operation. Verify digest, approval, runtime identity, tenant/environment, and expiry. Resolve the vault reference inside the runtime without returning the credential. Invoke only the registry endpoint and permitted MCP tools. Run initialize, tools/list, and the approved operation. Record a sanitized result and destroy transient binding material.

If no authorized execution tool exists, return the sealed descriptor without executing it.

## Prohibitions
No raw credentials, vault-value calls, inferred endpoints, fabricated IDs, cross-tenant bundles, consent bypass, permission broadening, or surrogate IDs as production IDs. Do not store executable descriptors in chat, email, tickets, general SharePoint/OneDrive folders, or system maps.
