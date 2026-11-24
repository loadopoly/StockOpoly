# Microsoft Graph retrieval patterns

Use equivalent connected tools when direct HTTP is unavailable.

1. Applications by app ID or display name:
   - `/applications?$filter=appId eq '{appId}'`
   - `/applications?$filter=displayName eq '{displayName}'`
2. Service principals:
   - `/servicePrincipals?$filter=appId eq '{appId}'`
3. Owners:
   - `/applications/{application-id}/owners`
   - `/servicePrincipals/{sp-id}/owners`
4. Delegated permission grants:
   - `/oauth2PermissionGrants?$filter=clientId eq '{sp-id}'`
5. Application role assignments granted to the client:
   - `/servicePrincipals/{sp-id}/appRoleAssignments`
6. Resolve resource permissions:
   - `/servicePrincipals/{resource-sp-id}?$select=displayName,oauth2PermissionScopes,appRoles`
7. Optional health evidence:
   - service-principal sign-in logs only when authorized and requested.

Use read permissions appropriate to the tenant, commonly `Application.Read.All` and `DelegatedPermissionGrant.Read.All`; add `Directory.Read.All` only when necessary for directory-wide resolution. Never request write scopes for retrieval.
