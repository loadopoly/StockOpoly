# Local OLAP credential-anchor vault

## Star schema

### FactCredentialAnchor
- anchor_key
- vault_reference_key
- tenant_key
- environment_key
- provider_key
- connector_key
- client_key
- resource_key
- workload_key
- state_key
- observed_at_key
- expires_at_key
- value_fingerprint
- value_length
- occurrence_count
- source_count
- raw_value_included = false

### Dimensions
- DimTenant
- DimEnvironment
- DimProvider
- DimConnector
- DimClient
- DimResource
- DimWorkload
- DimAnchorState
- DimTime
- DimSource

## Permitted measures
- anchor count
- source count
- unresolved count
- expiring-within-7/30/90-days count
- enabled/disabled count
- ambiguous relationship count

## Prohibited columns
No secret value, token, password, key material, authorization code, signed assertion, cookie, credentialed connection string, or decrypted vault payload.

## Secret reference contract
The OLAP row may store only an opaque reference, version/key ID, short SHA-256 fingerprint, provider, expiry, owner group, tenant/environment, and authoritative evidence ID.
