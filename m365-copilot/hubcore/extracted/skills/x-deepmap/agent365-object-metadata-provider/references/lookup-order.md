# Lookup order

1. Agent 365 administration for environment, Work IQ, agent and MCP registration objects.
2. Microsoft Graph/Entra for applications, service principals, owners and grants.
3. Power Platform/Dataverse administration for environments, solutions, connectors, connections and connection references.
4. Live MCP endpoint/process for read-only health metadata.
5. Deployment output and approved fulfillment records for supporting evidence.
6. DeepWork repository for query anchors and placeholder mapping only.

Typical read permissions may include `Application.Read.All` and `DelegatedPermissionGrant.Read.All`; use `Directory.Read.All` and `AuditLog.Read.All` only when required. Product-specific administrative readers may be required for Agent 365 and Power Platform metadata. Never request write permission for this skill.
