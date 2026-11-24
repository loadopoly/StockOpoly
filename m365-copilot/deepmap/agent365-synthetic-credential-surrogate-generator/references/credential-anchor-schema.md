# Credential anchor candidate schema

Raw credential values are not permitted in generated schemas, ledgers, reports, logs, or bundles.

```json
{
  "anchorId": "anchor-local-id",
  "category": "vaultReference|connectionReference|managedIdentity|certificateBinding|secretReference|tokenReference",
  "sourceId": "file-or-object-id",
  "sourcePath": "json/path",
  "tenantId": "verified-or-null",
  "environmentId": "verified-or-null",
  "provider": "string-or-null",
  "connector": "string-or-null",
  "clientId": "verified-or-null",
  "resourceServicePrincipalId": "verified-or-null",
  "keyIdOrVersion": "metadata-only",
  "expiresAt": "timestamp-or-null",
  "valueFingerprint": "sha256-prefix",
  "state": "candidate|relationally-matched|ambiguous|sensitive-anchor-detected|rejected-sensitive-source",
  "rawValueIncluded": false
}
```

When sensitive material is detected, preserve only its path, category, length, and SHA-256 fingerprint. The source must be quarantined and the output must receive a non-authenticating synthetic replacement.
