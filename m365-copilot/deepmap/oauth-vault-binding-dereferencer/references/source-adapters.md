# Source adapters
- Power Platform/Copilot: read environment, connector, connection, connection reference, owner, auth type, status, and IDs. Never credential parameters.
- Microsoft Entra: read app, service principal, grants, assignments, managed identity, owners, certificate metadata. Never secrets or tokens.
- Azure Key Vault: metadata only: name, version, enabled, content type, tags, validity, recovery state, key ID/thumbprint. Never value retrieval.
- Agent 365 MCP registry: environment, registration ID, canonical URL, approval/enabled state, auth type, health metadata. Never infer URLs.
