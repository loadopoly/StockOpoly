---
name: agent365-placeholder-to-sealed-binding
description: detect and remove surr-* and sim-* placeholders from agent 365, oauth, power platform, and mcp configuration files, resolve them only to authoritative non-secret object references, and generate sealed reference-only binding bundles for approved runtimes. never generates, retrieves, exports, or returns credential values.
---
# Agent 365 Placeholder-to-Sealed-Binding

## Purpose
Sanitize configuration artifacts containing `surr-*`, `sim-*`, template tokens, or inferred IDs. Resolve each placeholder to an authoritative tenant object reference and create a sealed, reference-only deployment descriptor.

This skill must never convert placeholders into secret values, tokens, passwords, private keys, authorization codes, assertions, session cookies, or credential-bearing connection strings.

## Workflow
1. Scan JSON, YAML, Markdown, and manifest files for `surr-*`, `sim-*`, `<YOUR_...>`, `${...}`, and local presentation IDs.
2. Create an immutable backup and SHA-256 input digest.
3. Classify each placeholder by expected object type: tenant, environment, client application, service principal, OAuth/connection reference, MCP registration, canonical endpoint, runtime identity, approval reference, or health evidence.
4. Query only authoritative administrative metadata sources:
   - Agent 365 administration for environments and MCP registrations;
   - Microsoft Graph/Entra for applications, service principals, grants, and consent;
   - Power Platform/Dataverse for connections and connection references;
   - registry APIs for canonical MCP endpoints.
5. Replace a placeholder only when the returned object is verified in the same tenant/environment and its relationship evidence is complete.
6. Do not write resolved values into the original file. Generate a new sanitized descriptor and a change manifest.
7. Pass the descriptor through the OAuth surrogate credential detector.
8. Generate a sealed executable binding descriptor through the Agent 365 sealed executable binding bundler.
9. Return only references, fingerprints, permission names, expiry metadata, and evidence IDs. Never return the value behind a vault reference.

## Required blocking behavior
Block output when:
- any source value is a raw credential;
- an object cannot be authoritatively resolved;
- a `surr-*` or `sim-*` value would remain in a production-ID field;
- tenant/environment values disagree;
- consent/grants lack authoritative evidence;
- an MCP endpoint was inferred instead of registry-returned;
- the destination is chat, email, a ticket, a general SharePoint folder, OneDrive sync, or a system map;
- no approved runtime identity and approval reference are supplied.

## Output artifacts
- `sanitized-config.json`: placeholders removed or marked unresolved; no secrets.
- `resolution-manifest.json`: placeholder path, expected type, verified reference, evidence, and status.
- `sealed-binding-descriptor.json`: reference-only, short-lived descriptor for an authorized runtime.
- `validation-report.json`: credential scan, tenant/environment checks, consent and registry checks.

## Security boundary
The approved runtime may dereference a vault binding internally at execution time. The skill and its output must never receive or expose the resolved credential. A sealed binding descriptor is credential-adjacent and must be stored only in an approved deployment system with RBAC, encryption, audit logging, and short retention.
