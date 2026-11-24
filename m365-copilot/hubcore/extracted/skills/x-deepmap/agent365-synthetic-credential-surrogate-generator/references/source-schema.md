# Sanitized source export schema

```json
{
  "sourceRoot": "exact folder URL",
  "objects": [
    {
      "sourceId": "file-or-object-id",
      "kind": "tenant|environment|agent|mcpRegistration|oauthReference|application|servicePrincipal|grant|skill|manifest",
      "logicalName": "string",
      "environment": "string-or-null",
      "workload": "string-or-null",
      "relationships": [],
      "metadata": {},
      "evidenceReference": "string"
    }
  ]
}
```

Do not include credential values.
