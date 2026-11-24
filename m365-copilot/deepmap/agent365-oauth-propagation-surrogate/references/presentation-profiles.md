# Presentation profiles

## Delegated OAuth profile
Required metadata: client ID/SP ID, resource SP ID/name, scopes, consent type, target principal if user-specific, redirect URI, token audience, state, approval reference.

## Application permission profile
Required metadata: client SP ID, resource SP ID/name, appRoleId and resolved value, assignment state, approval reference.

## OAuth vault/connection profile
Required metadata: environment ID, connector ID, connection ID, connection-reference logical name/ID, OAuth reference ID, provider, auth type, owner, status. Never include credential values.

## MCP profile
Required metadata: environment ID, MCP registration ID, server name, canonical URL, transport, auth type, audience, required scopes/app roles, approval/enabled state, expected tools, health gate.

## Administrative fulfillment profile
Required metadata: target system, operation, desired display name, owners, redirect URIs, identifier URIs, requested scopes/roles, environment, business justification, approval dependencies, and exact returned fields required.
