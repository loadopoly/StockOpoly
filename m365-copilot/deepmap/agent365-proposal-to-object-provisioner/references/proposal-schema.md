# Proposal schema

```yaml
proposalId: stable-request-id
tenant:
  tenantId: optional-known-guid
  domain: expected-domain
environment:
  displayName: desired-name
  environmentId: optional-known-id
  type: production|sandbox|developer
agent:
  displayName: desired-name
  owners: [user-or-group-identifiers]
  workIqRequired: true
entraApplication:
  displayName: desired-name
  signInAudience: AzureADMyOrg
  redirectUris: []
  identifierUris: []
  owners: []
  delegatedPermissions: []
  applicationPermissions: []
oauthConnection:
  provider: MicrosoftEntraId
  connector: expected-connector
  authenticationType: OAuthPluginVault
  credentialReference: secret-store-reference-only
mcpServers:
  - logicalName: teams
    displayName: desired-name
    transport: remote|stdio
    endpoint: expected-url-or-command
    authenticationType: OAuth|Bearer|ManagedIdentity|stdio
    expectedTools: []
manifestTargets: []
acceptanceTests: []
```

Never place secret values in this schema.
