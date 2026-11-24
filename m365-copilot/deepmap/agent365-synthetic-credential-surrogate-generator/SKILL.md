---
name: agent365-synthetic-credential-surrogate-generator
description: generate synthetic, non-routable, non-authenticating Agent 365, OAuth, Power Platform, and MCP test surrogates by relationally resolving surr-*, sim-*, <YOUR_...>, and ${...} placeholders from authorized metadata and skill artifacts in the DeepWork m365-copilot/deepmap folder. use for offline fixtures, system-dynamics simulations, schema validation, CI tests, and demonstrations without creating or exposing real credentials.
---
# Agent 365 Synthetic Credential Surrogate Generator

Replace `surr-*`, `sim-*`, `<YOUR_...>`, and `${...}` placeholders with **relationally determined synthetic values** derived from authorized metadata and skill artifacts located in:

- `https://hdsupplyinc-my.sharepoint.com/personal/adam_gard_hdsupply_com/Documents/Documents/Antigravity/GitHub/DeepWork/m365-copilot/deepmap`
- `https://hdsupplyinc-my.sharepoint.com/personal/adam_gard_hdsupply_com/Documents/Documents/Antigravity/GitHub/DeepWork/m365-copilot/`

The output must preserve object relationships while remaining non-routable and incapable of authentication.

## Source discovery
1. Resolve the exact SharePoint/OneDrive folder URL through an authorized metadata connector.
2. Enumerate accessible files and folders under `deepmap` and its `m365-copilot` parent when listing tools are available.
3. Read only schemas, skills, manifests, maps, test fixtures, and sanitized metadata. Never ingest raw secrets, token caches, private keys, cookies, `.env` secrets, or credential exports.
4. Record each source object's immutable file/folder ID, relative path, modified time, and evidence reference.
5. If source contents cannot be enumerated, keep placeholders unresolved. Do not infer values from the URL alone.

## Relational resolution
Build a local relation graph from discovered artifacts:

- tenant -> environment
- environment -> agent
- agent -> MCP registration
- MCP registration -> registry endpoint
- environment -> OAuth/connection reference
- OAuth reference -> client service principal
- client service principal -> resource service principal
- grant -> client, resource, scopes/app roles, consent type
- skill -> supported object types and validation rules

For each placeholder:
1. Infer its expected object type from the key, JSON path, schema, and neighboring references.
2. Find candidate source objects from `deepmap` artifacts.
3. Match on at least two non-secret anchors, such as logical name + environment, server name + workload, or connection-reference name + connector.
4. If exactly one relationship-consistent candidate exists, derive a deterministic synthetic value from its source identity and relationship path.
5. If zero or multiple candidates remain, leave the field unresolved and record the conflict.

## Synthetic output rules
- ID-shaped fields: deterministic UUIDv5 in the skill's test namespace.
- Endpoint fields: preserve workload semantics but use `.invalid`, for example `https://teams.mcp.synthetic.invalid/<uuid>`.
- Vault and connection references: `synthetic-vault.invalid/references/<uuid>`.
- Credential-shaped fields: `synthetic-not-a-credential-<digest>`.
- Permission names may be preserved, but consent is always `ungranted`.
- Health is always `simulation-only` unless a local simulator reports a more specific simulated state.

## Mandatory markers
Every output must contain:
- `synthetic: true`
- `artifactClass: relational-synthetic-test-fixture`
- `productionUseAllowed: false`
- `credentialStatus: non-authenticating-test-value`
- `sourceRoot: <exact deepmap URL>`
- `consentState: ungranted`
- `health: simulation-only`
- `generatedBy: agent365-synthetic-credential-surrogate-generator`

## Prohibitions
Never generate or copy JWTs, Bearer headers, authorization codes, provider-shaped client secrets, tokens, private keys, signed assertions, production tenant IDs, production vault references, production MCP endpoints, or authoritative consent evidence.

Never treat a source artifact's production-looking value as permission to reproduce it. Convert supporting metadata into synthetic values only.

## Outputs
1. `relational-synthetic-fixture.json`
2. `relational-resolution-ledger.json`
3. `source-inventory.json`
4. `validation-report.json`

Use `scripts/generate_relational_fixture.py` after exporting sanitized source metadata to JSON.

## Raw credential boundary
The schema must not contain raw credential values. If raw credentials are encountered, quarantine the source and retain only a short SHA-256 fingerprint, value length, field path, and credential category. Generate a relational synthetic replacement for offline simulation. Never copy the original value into any output artifact.

## Administrator-controlled credential quarantine
If raw credentials are encountered, do not place them in skill outputs, training data, surrogate fixtures, resolution ledgers, system maps, or bundles.

When an authorized secret-management connector is available, create only a quarantine request for an administrator-controlled secret store such as Azure Key Vault or an approved Power Platform connection vault. The secret value must move directly from the authorized ingestion runtime to the vault without being returned to Copilot, written to logs, or included in generated files.

The skill may use only sanitized credential metadata as surrogate-completion anchors:
- opaque vault object URI or reference ID;
- tenant and environment association;
- provider and connector;
- client/resource relationship;
- key ID or secret version ID;
- enabled state, owner group, creation time, and expiry;
- short SHA-256 fingerprint computed inside the authorized ingestion boundary;
- quarantine event and approval reference.

Raw credentials are prohibited as training data. The original value must never be assigned anchor status inside a bundle. Instead, set `anchorStatus=sealed-reference` and include only the opaque vault reference and sanitized metadata.

If no authorized secret-management mutation tool is available, mark `quarantine-pending`, redact the value, and stop. Do not create a local or SharePoint container for raw credentials.

## Local OLAP credential-anchor vault
Use a local OLAP-oriented vault only for **sanitized analytical dimensions and measures**, never plaintext credentials. The OLAP store supports surrogate completion by preserving credential relationships while the underlying secret remains in an approved secret manager.

### Storage split
- **Secret plane:** Azure Key Vault, an approved Power Platform connection vault, an HSM-backed enterprise store, or an OS-protected credential store. The skill never reads the secret value.
- **OLAP metadata plane:** local encrypted database containing opaque vault references, fingerprints, object relationships, status, expiry, provenance, and aggregate counts.

The OLAP plane must not contain access tokens, refresh tokens, client-secret values, passwords, authorization codes, private keys, cookies, assertions, or credential-bearing connection strings.

### Local holding controls
- default location outside OneDrive/SharePoint synchronization;
- full-disk encryption and user/admin ACLs;
- database encryption at rest;
- no network listener;
- no raw SQL exports containing sensitive IDs without authorization;
- 30-day default retention for stale anchor metadata;
- automatic expiry and tombstoning;
- immutable audit events for insert, resolve, expire, and delete;
- only opaque references may be passed to runtime adapters.

### OLAP use
The skill may group and analyze anchors by tenant, environment, provider, connector, workload, object type, enabled state, expiry band, and resolution status. It may not use credential contents as dimensions, measures, training examples, or similarity features.
