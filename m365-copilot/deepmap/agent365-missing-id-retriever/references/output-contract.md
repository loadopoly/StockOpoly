# Output contract

## Executive result
State whether the tenant registration chain is complete and whether runtime health is verified.

## Authoritative inventory
For every connection include:
- workload/name;
- environment name and ID;
- Work IQ registration state;
- client ID (`application.appId`);
- application object ID;
- service-principal ID;
- OAuth/connection-reference name and ID;
- MCP registration ID, server name, and canonical URL;
- authentication type;
- delegated grants;
- application grants;
- consent/approval state;
- connection health and test timestamp;
- source system and evidence reference for every field.

Use statuses: `verified`, `not registered`, `permission blocked`, `connector unavailable`, `not applicable`, `placeholder`, or `conflict`.

## Evidence gaps
For each unresolved field list:
- exact lookup attempted;
- authoritative scope searched;
- reason it remains unresolved;
- minimum read role/scope or connector required;
- approved escalation/request route.

## Security
Never include secrets or tokens. Mask tenant-sensitive values only if organizational policy requires it; do not mask IDs the user explicitly requested when access is authorized.
