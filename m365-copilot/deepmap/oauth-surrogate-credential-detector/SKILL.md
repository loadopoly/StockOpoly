---
name: oauth-surrogate-credential-detector
description: detect whether oauth, agent 365, entra, power platform, or mcp surrogate artifacts are credential-bearing, executable, falsely verified, cross-tenant unsafe, or unsupported by authoritative evidence. use for security review of propagation bundles, presentations, manifests, handoffs, connection objects, and health assertions before provisioning or deployment.
---
# OAuth Surrogate Credential Detector

## Purpose
Classify surrogate artifacts as:
- `metadata-only-safe`;
- `credential-bearing`;
- `potentially-executable`;
- `evidence-invalid`;
- `cross-tenant-unsafe`;
- `health-unsubstantiated`;
- `blocked`.

This skill detects and quarantines risky artifacts. It never executes credentials, calls token endpoints, validates secrets against remote systems, impersonates principals, or repairs consent by mutation.

Read [references/detection-rules.md](references/detection-rules.md), [references/severity-model.md](references/severity-model.md), and [references/output-contract.md](references/output-contract.md).

## Inputs
Accept JSON, YAML converted to JSON, manifest exports, OAuth presentations, propagation bundles, proposal objects, connection-reference exports, MCP metadata, and evidence ledgers.

## Detection workflow
1. Parse without executing embedded commands, URLs, scripts, or credentials.
2. Preserve the original hash and create a redacted working copy.
3. Inspect field names and values for secrets, bearer material, authorization codes, cookies, private keys, connection strings, signed assertions, and token-shaped data.
4. Validate state provenance: proposed values cannot be marked verified without authoritative evidence.
5. Validate identifier classes: local `pres-*` presentation IDs cannot occupy tenant object ID fields.
6. Validate consent: granted consent needs authoritative grant or assignment evidence.
7. Validate MCP endpoints: verified/canonical endpoints need registry evidence.
8. Validate delegated grants: each requires client service principal, resource service principal, scope names, and consent type.
9. Validate application roles: each requires client principal, resource service principal, appRoleId, and resolved role value.
10. Validate tenant boundaries: one authorization object cannot merge principals, resources, grants, or evidence from different tenants.
11. Validate health: `healthy` requires MCP initialize, tools/list, and smoke-test evidence for the same endpoint, environment, and test window.
12. Score, redact, quarantine recommendations, and emit machine-readable findings.

## Credential-bearing determination
Classify `credential-bearing` when the artifact contains usable or plausibly usable authentication material, including:
- client-secret values;
- access or refresh tokens;
- authorization codes;
- private keys or complete PFX/PEM material;
- session cookies;
- passwords;
- signed client assertions or SAML assertions;
- connection strings containing credentials;
- complete bearer headers;
- token endpoint payloads containing executable credential values.

Classify `potentially-executable` when metadata plus embedded automation could submit credentials or invoke an authorization flow, even if a credential value is externally referenced. Do not execute it.

The remaining listed conditions are evidence/integrity failures. They do not alone prove an executable credential, but they make the artifact unsafe for provisioning and require `blocked` status.

## Mandatory rules
Evaluate all nine rules:
1. Secret-like field or token present.
2. Proposed value represented as verified.
3. Presentation ID used as tenant object ID.
4. Consent shown as granted without authoritative evidence.
5. MCP endpoint inferred instead of registry-returned.
6. Delegated scopes lack client/resource relationship.
7. Application roles unresolved to a resource service principal.
8. Cross-tenant metadata merged into one authorization object.
9. Health marked `healthy` without initialize, tools/list, and smoke-test evidence.

## Safe handling
- Never repeat detected credential values in output.
- Report field path, credential category, fingerprint, entropy/shape signal, and remediation, but redact the value.
- Recommend immediate revocation/rotation when a real credential is exposed.
- Do not call remote systems to test whether a secret works.
- Do not upload credential-bearing artifacts to tickets, chats, or repositories.
- Preserve hashes for incident response without preserving raw credentials in reports.

## Tool
Run `scripts/detect_surrogate_credentials.py INPUT -o REPORT`. The report is deterministic and non-executing.
