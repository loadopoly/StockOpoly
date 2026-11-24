# Administrator-controlled credential quarantine

## Required architecture
1. Authorized ingestion runtime detects credential material.
2. Runtime sends the value directly to an approved secret store using a write-only ingestion path.
3. Secret store returns an opaque object reference or version ID.
4. Runtime discards the plaintext value from memory.
5. Skill receives only sanitized metadata and the opaque reference.
6. Surrogate generator uses metadata relationships, never credential contents, for completion.

## Approved metadata bundle
```json
{
  "anchorStatus": "sealed-reference",
  "rawValueIncluded": false,
  "vaultReference": "opaque-reference",
  "vaultProvider": "AzureKeyVault|PowerPlatformConnectionVault|approved-enterprise-store",
  "tenantId": "verified-or-null",
  "environmentId": "verified-or-null",
  "provider": "string-or-null",
  "connector": "string-or-null",
  "clientId": "verified-or-null",
  "resourceServicePrincipalId": "verified-or-null",
  "keyIdOrVersion": "metadata-only",
  "valueFingerprint": "sha256-prefix",
  "expiresAt": "timestamp-or-null",
  "quarantineEventId": "audit-reference",
  "approvalReference": "admin-approval-reference"
}
```

## Prohibited destinations
Never save plaintext credentials in SharePoint, OneDrive, Teams, Outlook, tickets, source control, local fixture directories, system maps, model-training corpora, prompts, logs, or downloadable bundles.
