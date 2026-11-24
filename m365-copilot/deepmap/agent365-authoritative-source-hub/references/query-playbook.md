# Query playbook

## Agent 365
Enumerate visible environments before exact lookup. Search agents and MCP registrations by exact server name, agent name, owner, namespace, URL host, and environment. Retrieve registration detail and health.

## Microsoft Graph
- Applications by exact appId, displayName, redirect URI, identifier URI, or owner.
- Service principals by appId.
- Owners for both application and service principal.
- Delegated grants filtered by client service-principal ID.
- App-role assignments on the client service principal.
- Resolve resource scope and role IDs against the resource service principal.

## Power Platform
Enumerate environments; inspect managed and unmanaged solutions; search custom connectors, connections, and connection references by logical name, connector ID, connection ID, owner, and solution.

## Repository and deployment
Search exact tokens and names: `<YOUR_ENV_ID>`, `<YOUR_ENTRA_OAUTH_REFERENCE_ID>`, `mcp_TeamsServer`, `mcp_CalendarTools`, `mcp_ODSPRemoteServer`, `OAuthPluginVault`, `deepwork_moe`, redirect URI and host.

## Support evidence
Search exact KB numbers, request/change identifiers, application display name, server name, owner, and returned GUID. Do not search only generic terms when exact anchors are known.
