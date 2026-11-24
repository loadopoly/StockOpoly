# Object metadata schema

## Agent 365 environment
`environmentId`, `displayName`, `tenantId`, `region`, `environmentType`, `state`, `createdAt`, `modifiedAt`, `sourceReference`.

## Work IQ
`registrationState`, `enabledState`, `tenantId`, `environmentId`, `licenseOrEntitlementState`, `modifiedAt`, `sourceReference`.

## Entra application
`clientId` = `application.appId`; `applicationObjectId` = `application.id`; `displayName`, `signInAudience`, `publisherDomain`, `owners`, `identifierUris`, `redirectUris`, `requiredResourceAccess`, credentials metadata with `keyId`, type, start and expiry only.

## Service principal
`servicePrincipalId`, `appId`, `displayName`, `servicePrincipalType`, `accountEnabled`, `appRoleAssignmentRequired`, `owners`, `tags`.

## Permission grants
Delegated: `grantId`, client SP, resource SP/name, scopes, consentType, principal when applicable.
Application: `assignmentId`, client SP, resource SP/name, appRoleId and resolved value.

## Power Platform
`environmentId`, `environmentName`, `organizationId`, `organizationUrl`, `solutionId`, `solutionUniqueName`, `solutionVersion`, `connectorId`, `connectionId`, `connectionReferenceId`, `connectionReferenceLogicalName`, `oauthReferenceId`, `authenticationType`, `owner`, `status`.

## MCP registration
`mcpRegistrationId`, `environmentId`, `serverName`, `canonicalUrl`, `transport`, `authenticationType`, `enabledState`, `approvalState`, `owner`, `createdAt`, `modifiedAt`, `health`, `lastTestedAt`, `sanitizedError`.
