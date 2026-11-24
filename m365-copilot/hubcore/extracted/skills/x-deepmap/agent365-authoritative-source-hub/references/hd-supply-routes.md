# HD Supply source and escalation routes

## Published knowledge routes
- `KB0019663` — **Azure Application Registration Requests [TAC]**. Use for creating, changing, or removing Azure/Entra application registrations and for obtaining returned app/client and service-principal identifiers.
- `KB0018029` — **PowerPlatform Support [TAC]**. Use for Power Apps, Power Automate, Dataverse, environments, connections, custom connectors, and connection references.

## Catalog routes
- **Microsoft 365 Service Request** — use for Microsoft 365 platform administration, integrated apps, tenant configuration, Agent 365, and Work IQ routing when no dedicated catalog item is exposed.
- **AI Tools Inquiry** — use for Microsoft Copilot technical inquiries, use-case review, and AI tooling ownership/routing.

## Security and change evidence
- Security architecture/compliance review must document requested Microsoft Graph/API permissions, whether they are delegated or application permissions, whether they are write-capable, data classification, endpoint exposure, TLS, token storage, ownership, and rollback.
- Unified agent and app management evidence may reside in Teams admin center, Microsoft 365 admin center, ServiceNow changes, and integrated-app approval records.

## Fulfillment output contract
Ask fulfillment to return:
1. tenant ID;
2. `application.appId`;
3. `application.id`;
4. `servicePrincipal.id`;
5. owners;
6. delegated grants and application grants with resolved names;
7. consent state;
8. Agent 365/Power Platform environment ID;
9. Work IQ registration state;
10. OAuth/connection-reference ID;
11. MCP registration IDs and canonical URLs;
12. authentication type, approval state, and sanitized health result.
