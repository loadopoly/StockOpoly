# Executable simulation surrogate

```json
{
  "id": "sim-local-id",
  "kind": "environment|workIq|oauthBinding|mcpRegistration|folder|route|operation|gate|verification",
  "name": "string",
  "state": "proposed",
  "realReferences": {},
  "dependsOn": [],
  "preconditions": [],
  "effects": [],
  "rollback": [],
  "evidenceToEmit": [],
  "productionUseProhibited": true
}
```

`sim-*` IDs are local only. Real non-secret IDs from the map are stored in `realReferences` and never overwritten.
