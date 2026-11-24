# Evidence and status policy

## Evidence precedence
1. Live authoritative API response.
2. Administrative portal export or deployment response containing immutable IDs.
3. Approved support/change fulfillment containing returned immutable IDs.
4. Repository or solution manifest.
5. Email, chat, or narrative document.

## Status vocabulary
- `verified`: authoritative value returned and validated.
- `not registered`: complete authoritative enumeration proves absence.
- `permission blocked`: source exists but caller lacks required read access.
- `connector unavailable`: no connected tool can reach the authoritative source.
- `placeholder`: unresolved template token or example value.
- `conflict`: authoritative sources return different values.
- `unresolved`: supporting evidence exists but authoritative resolution is incomplete.
- `not applicable`: field does not apply, with reason.

## Citation ledger
For every value preserve:
- source system;
- object type and object ID when safe;
- evidence reference or support item number;
- retrieval timestamp;
- query/filter used;
- authoritative versus supporting classification.
