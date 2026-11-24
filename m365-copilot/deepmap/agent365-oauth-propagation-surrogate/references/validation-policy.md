# Validation policy

Fail validation if:
- a secret-like field or token is present;
- a proposed value is represented as verified;
- a presentation ID is used as a tenant object ID;
- consent is shown as granted without authoritative evidence;
- an MCP endpoint is inferred rather than returned by registry;
- delegated scopes lack a client/resource relationship;
- application roles are not resolved to a resource service principal;
- cross-tenant metadata is merged into one authorization object;
- health is `healthy` without initialize, tools/list, and smoke-test evidence.

Pass only metadata objects. These artifacts are not executable credentials.
