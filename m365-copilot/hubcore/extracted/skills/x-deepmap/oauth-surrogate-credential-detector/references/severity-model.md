# Severity model

- Critical: credential material exposed; private key; bearer/token; cross-tenant authorization merge.
- High: unproven verification/consent/endpoint/health; malformed authorization relationship.
- Medium: ambiguous identifier, unsupported provenance, incomplete owner or environment metadata.
- Low: formatting or non-security metadata issue.

Overall disposition:
- Any critical credential finding: `credential-bearing` and `quarantine`.
- Embedded executable flow plus external credential reference: `potentially-executable` and `block-execution`.
- Any R2-R9 high finding: `blocked` even without credentials.
- No findings: `metadata-only-safe`.
