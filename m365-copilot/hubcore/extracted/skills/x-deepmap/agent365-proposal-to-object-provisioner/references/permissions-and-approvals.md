# Permissions and approvals

## Read phase
Use the minimum read permissions supported by the connected APIs, commonly application and grant readers plus product-specific Agent 365 and Power Platform administrative readers.

## Write phase
Do not prescribe broad static write scopes. Discover the precise administrative operation and request the minimum tool permission or eligible role needed for that operation. Separate identities for detection and provisioning are preferred.

Require explicit confirmation for:
- application creation or mutation;
- owner assignment;
- delegated or application permission grants;
- administrator consent;
- OAuth connection creation;
- Agent 365 or Work IQ enablement;
- MCP registration;
- production manifest update.

Record approver, approval reference, operation, target, granted permission, and time. Never treat consent as implicit.
