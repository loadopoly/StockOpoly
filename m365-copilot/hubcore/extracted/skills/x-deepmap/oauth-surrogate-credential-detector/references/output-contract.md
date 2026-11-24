# Output contract

Return:
- input file SHA-256;
- overall classification and disposition;
- findings by rule ID;
- redacted field path, category, severity, and explanation;
- evidence expected and evidence found;
- affected tenant/object correlation IDs;
- remediation;
- safe-to-provision boolean;
- safe-to-store boolean;
- safe-to-share boolean.

Never include raw credential values. Use an 8-character SHA-256 fingerprint of the detected value only.
