# Surrogate schema

```json
{
  "surrogateId": "surr-local-correlation-id",
  "kind": "WorkIQRegistrationSurrogate|Agent365EnvironmentSurrogate|OAuthVaultReferenceSurrogate|MCPRegistrationSurrogate",
  "tenantId": {"value": null, "state": "verified|proposed|blocked"},
  "environmentId": {"value": null, "state": "verified|proposed|blocked"},
  "desiredMetadata": {},
  "actualObject": null,
  "reconciliation": {
    "status": "verified-existing|not-registered|permission-blocked|connector-unavailable|ambiguous|proposed-only",
    "anchors": [],
    "evidence": []
  },
  "requiredReturnedFields": [],
  "requiredApprovals": [],
  "prohibitedUses": ["credential", "token", "proof-of-consent", "tenant-object-id"],
  "createdAt": "ISO-8601"
}
```
