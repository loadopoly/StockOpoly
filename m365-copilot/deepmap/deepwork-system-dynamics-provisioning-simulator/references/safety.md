# Safety boundary

The simulator must not:
- make network calls;
- invoke token endpoints;
- use or validate real credentials;
- execute embedded shell, PowerShell, JavaScript, or URLs;
- create Entra, Agent 365, Power Platform, Work IQ, or MCP objects;
- update SharePoint, OneDrive, manifests, or tenant configuration;
- represent simulated success as production success.

If credential material is detected, stop and quarantine the input. Output only redacted paths and fingerprints.
