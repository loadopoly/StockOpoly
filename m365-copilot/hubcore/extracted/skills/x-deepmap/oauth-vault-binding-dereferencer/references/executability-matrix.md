# Executability matrix

| Conditions | Classification |
|---|---|
| Proposed names and no live binding | presentation-only |
| Real tenant/client/resource IDs but no resolvable binding | security-sensitive-metadata |
| Real IDs plus environment-scoped non-exportable alias, resolution disabled | sealed-deployment-descriptor |
| Real IDs, production endpoint, and resolvable binding, but approval/runtime incomplete | deployment-capable |
| Same tenant/environment, explicit client/resource, authoritative consent, registry endpoint, enabled binding, authorized runtime | executable-credential-chain |
| Secret, token, password, private material, assertion, or authorization code present | credential-bearing |
