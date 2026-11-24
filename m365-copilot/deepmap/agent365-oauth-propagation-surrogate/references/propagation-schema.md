# Propagation bundle schema

```json
{
  "bundleVersion": "1.0",
  "proposalId": "string",
  "tenantId": {"value": "guid-or-null", "state": "verified|proposed|blocked"},
  "objects": [
    {
      "kind": "OAuthGrantPresentation|AppRolePresentation|OAuthConnectionPresentation|MCPBindingPresentation|AdministrativeFulfillmentPresentation",
      "presentationId": "stable-local-id",
      "sourceObjectIds": [],
      "targetObjectIds": [],
      "environmentId": null,
      "metadata": {},
      "state": "verified|proposed|blocked|not-applicable",
      "authoritativeEvidence": [],
      "requiredApprovals": [],
      "requiredOperations": [],
      "prohibitedUses": ["credential", "token", "proof-of-consent"],
      "createdAt": "ISO-8601"
    }
  ],
  "blockedOperations": [],
  "validation": {}
}
```

Presentation IDs are local correlation IDs, not tenant object IDs. Prefix them `pres-` to avoid confusion.
