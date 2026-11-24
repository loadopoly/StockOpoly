---
name: agent365-oauth-propagation-surrogate
description: generate safe metadata-only oauth presentation and propagation objects from detected agent 365, entra, power platform, and mcp objects, while listing blocked or unsupported operations. use for administrative handoff, approval, deployment, or surrogate presentation artifacts that represent intended oauth bindings without impersonating a user, minting tokens, storing secrets, or claiming unperformed provisioning.
---
# Agent 365 OAuth Propagation Surrogate

## Purpose
Compose metadata from `agent365-object-metadata-provider` with plans from `agent365-proposal-to-object-provisioner`. Produce portable, non-secret OAuth presentation objects for approval, deployment handoff, and eventual binding to real tenant objects.

“Surrogate” means a metadata representation of an intended authorization relationship. It never means impersonation, token substitution, delegated-user simulation, or bypassing consent.

Read:
1. [references/blocked-operations.md](references/blocked-operations.md)
2. [references/propagation-schema.md](references/propagation-schema.md)
3. [references/presentation-profiles.md](references/presentation-profiles.md)
4. [references/validation-policy.md](references/validation-policy.md)

## Inputs
Accept:
- verified object metadata output;
- proposal/provisioner detection matrix and change set;
- requested OAuth audience, redirect URIs, scopes/app roles, owners, target environment, MCP registrations, and approval references.

Reject and redact secrets, bearer tokens, refresh tokens, authorization codes, client-secret values, private keys, cookies, and user passwords.

## Workflow
1. Normalize metadata and proposal fields.
2. List blocked and unsupported operations before generating artifacts.
3. Correlate verified objects by immutable IDs.
4. Create one propagation object per intended relationship:
   - application to service principal;
   - client service principal to resource service principal;
   - delegated grant presentation;
   - application-role presentation;
   - OAuth vault/connection-reference presentation;
   - MCP registration and environment binding;
   - administrative approval/consent presentation.
5. Mark every field as `verified`, `proposed`, `blocked`, or `not-applicable`.
6. Emit artifacts using the schema and presentation profiles.
7. Validate that no artifact contains credential material or falsely claims consent/creation.
8. Give the provisioner only the verified IDs and proposed operations. The provisioner must still detect, confirm, execute, and re-read actual objects.

## Blocked or unsupported operations
Always list these categories when applicable:
- minting or exchanging OAuth tokens;
- creating client secrets, certificates, or private keys;
- simulating or impersonating a user, service principal, managed identity, or administrator;
- bypassing Conditional Access, MFA, admin consent, publisher verification, tenant policy, or DLP;
- asserting a grant, consent, registration, approval, or health result that was not returned by an authoritative service;
- constructing fake GUIDs, OAuth vault references, MCP registration IDs, canonical URLs, or environment IDs;
- using a surrogate object as an access credential;
- propagating delegated consent across tenants, environments, users, or resources without an authorized platform operation;
- applying application permissions or app-role assignments without explicit approval;
- registering Agent 365/Work IQ/MCP objects when no mutation connector is available;
- writing secrets into manifests, repositories, tickets, or presentation artifacts;
- using owner metadata as proof of authorization;
- updating production manifests before object creation, consent, and binding are verified.

For a blocked platform operation, generate an administrative request object instead of an executable mutation.

## Artifact types
### OAuthGrantPresentation
Describes an intended or verified delegated grant. Includes client and resource service-principal IDs, scopes, consent type, principal when applicable, state, evidence, and approval requirements.

### AppRolePresentation
Describes an intended or verified application-role assignment. Includes principal, resource, app role ID/value, state, evidence, and approval.

### OAuthConnectionPresentation
Describes a Power Platform/Copilot OAuth vault or connection-reference binding without credentials.

### MCPBindingPresentation
Describes the environment, registration, canonical URL, auth type, expected audience/scopes, and health requirements for an MCP server.

### AdministrativeFulfillmentPresentation
Contains the exact metadata and returned fields needed when provisioning tools are unavailable.

## Output requirements
Return:
1. blocked/unsupported operation register;
2. propagation object bundle in JSON;
3. human-readable OAuth approval presentation;
4. provisioner handoff containing only verified IDs and proposed operations;
5. validation result and unresolved requirements.

Use `scripts/build_propagation_objects.py` to generate deterministic artifacts from JSON inputs.
