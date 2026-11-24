---
name: oauth-vault-binding-dereferencer
description: safely dereference oauth vault and power platform connection-reference bindings into non-secret metadata, classify whether surrogate artifacts become deployment-capable or executable, and produce sanitized binding evidence for agent 365, entra, copilot, deepwork, and mcp audits. use when a surrogate contains a vault alias, oauth reference id, connection reference, managed identity, certificate binding, or runtime-resolvable authentication metadata.
---
# OAuth Vault Binding Dereferencer

## Purpose
Resolve a vault or connection binding to authoritative metadata only. Determine whether a surrogate remains presentation-only, becomes deployment-capable, or forms an executable credential chain.

Dereferencing never means retrieving, exporting, displaying, testing, or exchanging the underlying secret, token, private key, password, refresh token, or authorization code.

## Workflow
1. Require tenant, environment, artifact class, intended workload, caller authorization, and reference type.
2. Reject `surr-*`, `sim-*`, placeholders, or local aliases used as tenant object IDs.
3. Resolve an environment-scoped alias through an approved administrative metadata API.
4. Read only reference ID, provider, connector, tenant/environment, client/service principal, owner, auth method, resource/audience, scopes/app roles, consent evidence, enabled state, timestamps, expiry, and key/version ID.
5. Never invoke a secret-value, private-certificate, token, connection-string, or authorization-code endpoint.
6. Correlate the binding to the intended tenant, environment, client, resource, MCP registration, and registry-returned endpoint.
7. Classify the artifact using `references/executability-matrix.md`.
8. Emit a sanitized report using `references/output-contract.md`.

## Mandatory gates
- Tenant and environment must match.
- Client/resource relationship must be explicit.
- Consent requires authoritative grant or assignment evidence.
- MCP endpoint must be registry-returned.
- Managed identity requires resource/audience and assignment evidence.
- Certificate output is limited to key ID/thumbprint/expiry.
- Metadata dereference is not authentication success.
- Healthy status still requires initialize, tools/list, and a read-only smoke test.

## Handling executable chains
If classified `executable-credential-chain`, do not export the live binding into chat, email, SharePoint, OneDrive, tickets, repositories, or map files. Return only a sealed local correlation handle and sanitized metadata. Require an approved runtime identity and change reference. Restrict use to one tenant, environment, audience, endpoint, and time window.

## Composition
Use `agent365-object-metadata-provider` for authoritative objects, `oauth-surrogate-credential-detector` before and after dereference, and `agent365-proposal-to-object-provisioner` only after explicit confirmation for mutations. Store only sanitized metadata in `DEEPWORK_COMPLETED_MAP.md`.
