# Provisioning dependency graph

1. Tenant eligibility and administrative authority.
2. Agent 365/Power Platform environment.
3. Entra application.
4. Service principal.
5. Owners.
6. Permission grants and administrator consent.
7. OAuth connection and connection reference/vault binding.
8. MCP server registration.
9. Agent-to-tool/environment binding.
10. DeepWork manifest substitution.
11. Runtime and repository verification.

A downstream node must not execute until all required upstream nodes are verified. Capture every returned ID immediately and re-read the created object before continuing.
