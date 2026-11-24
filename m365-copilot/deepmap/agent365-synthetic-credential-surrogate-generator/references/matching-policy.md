# Matching policy

## Relational matching
A relational match requires at least two independent, non-secret anchors. Strong anchors include source object ID, logical name, environment, workload, schema kind, connector name, server name, and explicit relationship IDs. Display name alone is insufficient.

Statuses:
- `relationally-resolved`
- `unresolved`
- `ambiguous`
- `rejected-sensitive-source`

## Credential-value handling
Credential values must never be copied from DeepWork, SharePoint, OneDrive, Entra, Power Platform, an OAuth vault, local environment files, token caches, or MCP runtime output.

For credential-shaped test fields, generate only unmistakably synthetic values:

- `synthetic-not-a-credential-<digest>` for secret/password/token fields
- `https://synthetic-vault.invalid/references/<uuid>` for vault references
- `.invalid` endpoints for MCP and OAuth hosts
- deterministic UUIDv5 values for tenant, environment, application, service-principal, connection-reference, and registration ID-shaped fields

Synthetic values must be marked:

- `synthetic: true`
- `credentialStatus: non-authenticating-test-value`
- `productionUseAllowed: false`
- `consentState: ungranted`
- `health: simulation-only`

## Rejection rules
Reject and redact any source containing:
- access or refresh tokens
- OAuth authorization codes
- passwords or client-secret values
- private keys or exportable certificates
- cookies or signed assertions
- credential-bearing connection strings
- values that match real-provider credential formats

Record only the source path, value category, and a short SHA-256 fingerprint. Do not place raw credential values in fixtures, ledgers, reports, logs, or generated bundles.

Production bundlers must reject every artifact marked `synthetic: true`.

## Found credential-anchor candidates
The skill may use a discovered credential anchor only as a **non-secret relational signal**. Allowed anchor metadata:
- source file/object ID and JSON path;
- credential category (vault reference, connection reference, managed identity, certificate binding, secret reference, token reference);
- provider and connector name;
- tenant/environment association;
- client and resource service-principal IDs when independently verified;
- key ID, certificate thumbprint, secret version ID, created/expiry timestamps;
- enabled/disabled state and owner group;
- SHA-256 fingerprint of the original value, never the value itself.

Found anchors may improve candidate selection, but may not be copied into output. A credential anchor match requires:
1. same tenant and environment;
2. same provider/connector or binding type;
3. at least one independently verified client/resource or owner relationship;
4. no conflicting candidate;
5. source status not `rejected-sensitive-source`.

When a raw credential is found, classify it `sensitive-anchor-detected`, redact it, retain only its fingerprint and metadata, and generate a relational synthetic replacement. Never emit the original credential.
