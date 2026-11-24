# Permission policy

## Read-only audit baseline
Request only what the selected APIs require. Common Microsoft Graph permissions are:
- `Application.Read.All` for applications and service principals.
- `Directory.Read.All` only when directory-wide object resolution is required.
- `DelegatedPermissionGrant.Read.All` for delegated grant inspection.
- `AuditLog.Read.All` only when sign-in or audit evidence is explicitly required.

Power Platform and Agent 365 administration may require an eligible tenant role or an approved service principal. Treat role eligibility, API consent, and product licensing as separate checks.

## Mutation separation
Use a separate, explicitly approved administrative identity for registration or grant changes. Do not add broad write permissions to the audit identity. Record grant type, resource, permission, consent type, principal, approver, and timestamp.
