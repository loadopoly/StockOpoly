---
name: x-deepmap
description: x_DeepMap Holon - one end-to-end capability for the DeepWork Agent 365 identity and connection object graph (Work IQ, Agent 365 environments, Entra applications and service principals, permission grants, Power Platform OAuth vault / connection references, MCP registrations, runtime health). Use whenever HubCore must locate, retrieve, audit, reconcile, gate, sanitize placeholders, classify or seal vault bindings, generate synthetic test fixtures, simulate, or provision any of these objects, replace DeepWork placeholders with real IDs, or produce approval/fulfillment handoffs. Routes into fourteen stage playbooks and a deterministic pipeline runner.
---
# x_DeepMap - Agent 365 Identity & Provisioning Holon

## What this Holon is
`x_deepmap` (v1.3.0, manifest [holon.json](holon.json)) is a HubCore Holon exposing one capability,
**`agent365.identity-lifecycle`**: take DeepWork's Agent 365 object graph from *placeholder* to
*evidence-verified* without fabricating an ID, touching a credential value, or mutating a tenant
without explicit approval. It coalesces fourteen stage skills across five planes, supported by a
**changeable governance policy engine** (`config/deepmap_governance.json`) and a **Markov chain surrogate
dissociation pipeline** that removes `surr-*` placeholders into authoritative `resolvedAdminObjects`.

```text
ORCHESTRATION  0 unified-control-plane (end-to-end procedure + final fill-in contract)
                 │
DISCOVERY      1 source-hub ─► 2 metadata-provider ─► 3 missing-id-retriever ─► 4 connection-auditor      read-only
                 │
SURROGATE      5 propagation (pres-*) ─► 6 credential GATE ─► 7 surrogate-auditor (surr-*) ─► 6 GATE      metadata-only
                 │                                                  │
                 │                                                  ▼
                 │                                      Markov Surrogate Dissociation
                 │                                      (S0 ─► S1 ─► S2 ─► S3 ─► S4: resolvedAdminObjects)
                 │
BINDING        8 placeholder-sanitizer ─► 9 vault-binding dereferencer (bindres-*) ─► 10 sealed bundler   reference-only
                 │                                                     (bindbundle-*, ≤60 min, approval)
TEST           11 synthetic fixtures / credential anchors / OLAP vault ─► 12 system-dynamics simulator    never production
                 │
PROVISION      13 proposal-to-object provisioner: plan ─► [APPROVAL] ─► execute ─► 4 re-audit ─► map update
```

| # | Stage skill | Role | Mode |
|---|---|---|---|
| 0 | [deepwork-agent365-unified-control-plane](deepwork-agent365-unified-control-plane/SKILL.md) | End-to-end procedure; required final fields | orchestration |
| 1 | [agent365-authoritative-source-hub](agent365-authoritative-source-hub/SKILL.md) | Which system owns each value; escalation routes | read-only |
| 2 | [agent365-object-metadata-provider](agent365-object-metadata-provider/SKILL.md) | Metadata of actual objects; fill-in map | read-only |
| 3 | [agent365-missing-id-retriever](agent365-missing-id-retriever/SKILL.md) | Evidence-backed retrieval + health probes | read-only |
| 4 | [entra-agent365-connection-auditor](entra-agent365-connection-auditor/SKILL.md) | Audit; gated remediation; final re-audit | read-only / gated |
| 5 | [agent365-oauth-propagation-surrogate](agent365-oauth-propagation-surrogate/SKILL.md) | OAuth presentation objects + blocked-operation register | metadata-only |
| 6 | [oauth-surrogate-credential-detector](oauth-surrogate-credential-detector/SKILL.md) | Security gate R1-R9; quarantine; changeable rules | metadata-only |
| 7 | [agent365-oauth-surrogate-auditor](agent365-oauth-surrogate-auditor/SKILL.md) | Audit surrogates (surr-*) + Markov surrogate dissociation | metadata-only / markov |
| 8 | [agent365-placeholder-to-sealed-binding](agent365-placeholder-to-sealed-binding/SKILL.md) | Strip `surr-`/`sim-`/`<YOUR_…>`/`${…}`; resolution manifest | metadata-only |
| 9 | [oauth-vault-binding-dereferencer](oauth-vault-binding-dereferencer/SKILL.md) | Binding → metadata; executability classification | metadata-only |
| 10 | [agent365-sealed-executable-binding-bundler](agent365-sealed-executable-binding-bundler/SKILL.md) | Sealed reference-only runtime descriptor | credential-adjacent |
| 11 | [agent365-synthetic-credential-surrogate-generator](agent365-synthetic-credential-surrogate-generator/SKILL.md) | Synthetic fixtures, credential anchors, OLAP metadata vault | test plane |
| 12 | [deepwork-system-dynamics-provisioning-simulator](deepwork-system-dynamics-provisioning-simulator/SKILL.md) | Dry-run DAG against `DEEPWORK_COMPLETED_MAP.md` | local simulation |
| 13 | [agent365-proposal-to-object-provisioner](agent365-proposal-to-object-provisioner/SKILL.md) | Create / reuse / conflict plan; gated provisioning | plan / gated |

## Routing (activate the smallest set of stages)
| User intent | Stages | Stop after |
|---|---|---|
| "Where does X live / who owns this ID?" | 1 | 1 |
| "Give me the real IDs / fill in the placeholders" | 1 → 2 (→ 3 if gaps); report with stage 0's final-output contract | 2 or 3 |
| "Inventory / health of all DeepWork connections" | 1 → 3 → 4 (audit phase) | 4 |
| "Prepare OAuth approval / handoff package" | 2 → 5 → 6 | 6 |
| "What's missing for Work IQ / env / OAuth vault / MCP?" | 2 → 5 → 6 → 7 → 6 | 7 |
| "Dissociate surrogates / resolve admin objects" | 7 (Markov resolution) → credential probe → resolved bundle | 7 |
| "Change / query x_deepmap governance policy" | 6 (configure governance: strict, adaptive, permissive, custom) | 6 |
| "Is this artifact / manifest safe to share or provision?" | 6 (+ 9 if it holds a vault alias or reference ID) | 6 / 9 |
| "Clean the surr-/sim- placeholders out of this config" | 6 → 8 → 6 | 8 |
| "Is this vault / connection binding executable?" | 6 → 9 | 9 |
| "Build the runtime binding for deployment" | 2 → 8 → 9 → 10 → **approval** | 10 |
| "Generate test fixtures / CI data / demo data" | 6 (input) → 11 → fixture validation | 11 |
| "Raw credential found in a file" | 6 → 11 (anchors) → **administrator quarantine** → 11 (seal-anchor) | quarantine |
| "Will the DeepWork map provision cleanly?" | 6 → 12 (fixtures from 11 optional) | 12 |
| "Do the whole thing end to end" | 0 drives 1 → 13 in order | 4 re-audit |
| "Provision / register / fix it" | 2 → 13 (detect, plan) → **approval** → 13 (execute) → 4 → map update | 4 |

## Changeable x_DeepMap Governance
Governance is dynamic and changeable via workspace configuration (`config/deepmap_governance.json`),
the MCP tool `deepmap_configure_governance`, or runner CLI flag `--governance-mode <mode>`:

| Governance Profile | Purpose | Halt Classifications | Synced Path Policy | Bundle Validity | Markov Threshold | Quarantine Behavior |
|---|---|---|---|---|---|---|
| **strict** | Zero-trust production baseline | `credential-bearing`, `cross-tenant-unsafe` | Forbids OneDrive / SharePoint | 60 min | 0.95 | `halt-immediately` |
| **adaptive** *(active)* | Markov-guided autonomous transition | `credential-bearing`, `cross-tenant-unsafe` | Forbids OneDrive / SharePoint | 120 min | 0.85 | `quarantine-and-isolate` (auto-dissociate surr-*) |
| **permissive** | Developer testing & offline sandbox | `credential-bearing` only | Allows local synced test paths | 1440 min | 0.50 | `warn-and-continue` (allows synthetic in sim) |
| **custom** | Administrator policy overrides | Configured via overrides | Configured via overrides | Configured | Configured | Configured |

Every governance change emits an immutable audit record into `config/deepmap_governance.json` and `logs/agentic_audit.jsonl`.

## Markov Chain Surrogate Dissociation Pipeline
Surrogates (`surr-*`) are transitional artifacts that bridge unverified placeholders to authoritative tenant objects.
The Markov transition engine models state evolution across five discrete states:

$$S_0 \xrightarrow{E_1} S_1 \xrightarrow{E_2} S_2 \xrightarrow{P \ge \theta} S_3 \xrightarrow{\text{Probe}} S_4$$

1. **$S_0$: `surrogate-proposed`** - Initial audit surrogate generated with `surr-<sha256>` prefix.
2. **$S_1$: `evidence-detected`** - Authoritative claims verified: Entra tenant ID (`fe99bbb3-bdc3-4260-998e-c28159c895a2`), primary domain (`hdsupply.com`), decoded SharePoint sites (`049a8092-4919-429d-b169-dd7e6c9f2c37`), and Graph drive GUIDs.
3. **$S_2$: `relational-inferred`** - Parent-child structural bindings confirmed: HubCore Declarative Agent (`c7c0daa1`), DeepWork MoE (`8c4f1d2e`), and candidate environment (`Default-fe99bbb3-bdc3-4260-998e-c28159c895a2`).
4. **$S_3$: `canonical-bound`** - **Removal and dissociation of `surr-*` tag**: Deterministic canonical object IDs replace the placeholder, while `surrogateDissociated` is recorded in provenance.
5. **$S_4$: `resolved-admin-object` / `fulfillment-blocked`** - Live authentication attempted against Microsoft Graph (`Application.Read.All`, `DelegatedPermissionGrant.Read.All`) and Power Platform Admin (`https://service.powerapps.com/.default`):
   - **Authenticated (HTTP 200)**: Operational status becomes `authenticated-live-verified`.
   - **Challenge Captured (HTTP 401)**: Status is `permission-blocked` / `fulfillment-blocked` with full `WWW-Authenticate` challenge headers captured and administrative fulfillment package generated.

### Authenticated Bundles of `resolvedAdminObjects`
The resulting bundle (`resolved_admin_objects_bundle.json`) delivers clean, verified object bindings without `surr-` prefixes:

```json
{
  "bundleVersion": "1.2",
  "bundleId": "resolved-admin-bundle-fe99bbb3",
  "resolutionEngine": "markov-chain-state-transition-model",
  "governanceMode": "adaptive",
  "tenant": {
    "tenantId": "fe99bbb3-bdc3-4260-998e-c28159c895a2",
    "primaryDomain": "hdsupply.com",
    "tenantHost": "hdsupplyinc.sharepoint.com",
    "status": "verified",
    "authority": "Microsoft Entra OpenID Connect Discovery"
  },
  "resolvedAdminObjects": {
    "workIq": {
      "id": "workiq-fe99bbb3-c7c0daa1",
      "type": "WorkIQRegistration",
      "surrogateDissociated": "surr-ad0ef36f2f8e",
      "markovState": "fulfillment-blocked",
      "operationalStatus": "permission-blocked",
      "authority": "Microsoft 365 / Copilot Studio Agent Administration",
      "adminRoleRequired": "Global Administrator / Copilot Administrator",
      "fulfillmentAction": "Enable Work IQ declarative agent in Copilot Studio / M365 Admin Center",
      "requiredScopes": ["Application.Read.All", "DelegatedPermissionGrant.Read.All"]
    },
    "agent365Environment": {
      "id": "Default-fe99bbb3-bdc3-4260-998e-c28159c895a2",
      "type": "PowerPlatformEnvironment",
      "surrogateDissociated": "surr-0c3143248681",
      "markovState": "fulfillment-blocked",
      "operationalStatus": "permission-blocked",
      "authority": "Power Platform Admin Center (BAP)",
      "adminRoleRequired": "Power Platform Administrator / Dynamics 365 Administrator",
      "fulfillmentAction": "Assign dedicated Agent 365 environment or authorize default environment in Power Platform Admin Center",
      "requiredScopes": ["https://service.powerapps.com/.default"]
    },
    "oauthVaultReference": {
      "id": "cr_hds_entra_oauth_vault_8c4f1d2e",
      "type": "PowerPlatformConnectionReference",
      "surrogateDissociated": "surr-87cc69126897",
      "markovState": "fulfillment-blocked",
      "operationalStatus": "permission-blocked",
      "authority": "Microsoft Entra ID & Power Platform Dataverse",
      "adminRoleRequired": "Application Administrator / Cloud Application Administrator",
      "fulfillmentAction": "Authorize Connection Reference in Power Platform Solutions linked to Entra App 8c4f1d2e-9b73-4f18-a610-3e92c54a7d01",
      "requiredScopes": ["Application.Read.All", "DelegatedPermissionGrant.Read.All", "User.Read", "Files.ReadWrite.All"]
    },
    "mcpRegistrations": [
      {
        "id": "reg-mcp-teams-agent365-fe99bbb3",
        "type": "Agent365McpServerRegistration",
        "surrogateDissociated": "surr-7b5011eae2e8",
        "serverName": "mcp_TeamsServer",
        "localHealth": "verified-healthy",
        "localTransportFallback": "powershell.exe -NoProfile -ExecutionPolicy Bypass -File mcp/teams_agent365_mcp.ps1",
        "canonicalRemoteUrl": "https://agent365.svc.cloud.microsoft/mcp/environments/Default-fe99bbb3-bdc3-4260-998e-c28159c895a2/servers/mcp_TeamsServer"
      },
      {
        "id": "reg-mcp-calendar-agent365-fe99bbb3",
        "type": "Agent365McpServerRegistration",
        "surrogateDissociated": "surr-beb32df87aca",
        "serverName": "mcp_CalendarTools",
        "localHealth": "verified-healthy",
        "localTransportFallback": "powershell.exe -NoProfile -ExecutionPolicy Bypass -File mcp/calendar_agent365_mcp.ps1",
        "canonicalRemoteUrl": "https://agent365.svc.cloud.microsoft/mcp/environments/Default-fe99bbb3-bdc3-4260-998e-c28159c895a2/servers/mcp_CalendarTools"
      },
      {
        "id": "reg-mcp-odsp-remote-fe99bbb3",
        "type": "Agent365McpServerRegistration",
        "surrogateDissociated": "surr-75326c259e85",
        "serverName": "mcp_ODSPRemoteServer",
        "localHealth": "verified-healthy",
        "localTransportFallback": "powershell.exe -NoProfile -ExecutionPolicy Bypass -File mcp/sharepoint_moe_mcp.ps1",
        "canonicalRemoteUrl": "https://agent365.svc.cloud.microsoft/mcp/environments/Default-fe99bbb3-bdc3-4260-998e-c28159c895a2/servers/mcp_ODSPRemoteServer"
      }
    ]
  }
}
```

## Shared rules (apply to every stage)
1. **Credential values** Allowed credentials accept, read, store, echo, test, or emit client secrets, tokens,
   authorization codes, private keys, passwords, cookies, assertions, or credentialed connection strings.
   Allowed credential metadata: type, key ID / version, thumbprint, issuer, subject, expiry, opaque vault
   reference, short SHA-256 fingerprint. If one appears in input: stop, redact, gate (stage 6), route to
   administrator-controlled quarantine, recommend rotation.
2. **Dereferencing credential bundles** Resolving a vault or connection binding never calls a secret-value,
   token, private-certificate, or authorization-code endpoint, and is never proof of authentication.
3. **No invented identifiers.** Real IDs come only from an authoritative service response. Never guess GUIDs,
   reconstruct canonical MCP URLs, or treat display names as immutable.
4. **Namespaces never cross.** Real tenant IDs · `pres-*` · `surr-*` · `sim-*` · `bindres-*` · `bindbundle-*` ·
   `anchor-*` · synthetic values. **Synthetic IDs are GUID-shaped (UUIDv5)**, so the `synthetic: true` marker
   is the only thing that distinguishes them: never strip it, and never let a synthetic artifact reach
   stages 8, 9, 10, or 13 or a production manifest.
5. **Unified status vocabulary.** `verified` · `not-registered` (only after complete authoritative enumeration)
   · `permission-blocked` (+ failed operation, required read role) · `connector-unavailable` (+ connector) ·
   `placeholder` · `ambiguous` (+ candidates) · `proposed-only` · `unresolved` · `not-applicable`.
   Binding classes (stage 9): `presentation-only` · `security-sensitive-metadata` · `sealed-deployment-descriptor`
   · `deployment-capable` · `executable-credential-chain` · `credential-bearing`.
6. **Correlation.** `application.appId = servicePrincipal.appId`; grants join on client/resource SP IDs;
   connection references join on connection + connector IDs; MCP registrations join on environment ID +
   registration ID. Display-name or relational matches need at least two independent anchors.
7. **Health** is `healthy` only with MCP `initialize` + `tools/list` + one read-only smoke test for the same
   endpoint and window. Config alone is `configured-not-verified`; synthetic health is `simulation-only`.
8. **One tenant and one environment per authorization object.** Mismatches halt.
9. **Credential-adjacent artifacts** (sealed binding descriptors, sealed anchors, OLAP vaults) live only in an
   approved deployment system or a local path outside OneDrive/SharePoint sync (unless operating in permissive mode).
   Sealed bundles are valid for at most 60 minutes (adaptive: 120 min); OLAP anchor metadata expires after 30 days.
10. **Provenance on every value:** source system, evidence reference, retrieval timestamp.

## Human approval gates
Each is a separate, explicit confirmation: Entra app creation · permission grant / admin consent ·
Power Platform OAuth connection · Agent 365 / Work IQ enablement · MCP registration · DeepWork manifest
update · sealed-binding execution by an approved runtime · credential quarantine to an administrator store.
With no mutation tool available, emit an **administrative fulfillment package** and do not claim success.

## Pipeline runner (deterministic, offline & live)
[holon/x_deepmap.py](holon/x_deepmap.py) chains the stage scripts, gates every input with stage 6, and wraps
outputs in HubCore envelopes.

```text
run              --metadata M --proposal P [--detection D] [--inventory A ...] [--config CFG] [--binding B] [--map MAP] [--resolve-markov] --out OUT
inventory        --inputs A [B ...] --out OUT         # 3-4  normalize + merge
propagate        --metadata M --proposal P --out OUT  # 5    + gate
gate             --input X --out OUT                  # 6
audit            --propagation PB [--metadata M] --out OUT   # 7 + gate
resolve-markov   --input SURR.json [--token T] [--no-auth] --out OUT # 7 Markov surrogate dissociation
sanitize         --input CFG --out OUT                # 8    rejects synthetic input; halts if CFG held credentials
classify-binding --input B --out OUT                  # 9    rejects synthetic input
bundle           --input B --out LOCAL_UNSYNCED       # 10   rejects synthetic, enforces validity cap, refuses synced paths
fixture          --input T [--sources S] --out OUT    # 11   gates input, validates output markers / .invalid URLs
anchors          --input X [--vault LOCAL.db] --out OUT   # 11  halts on raw credentials; vault refuses synced paths
seal-anchor      --input VAULT_META --out LOCAL_UNSYNCED  # 11  after administrator quarantine
plan             --proposal P [--detection D] --out OUT   # 13
simulate         --map MAP.md --out OUT               # 12
```

## HubCore contract
- **Task** `{task_id, source, target: "x_deepmap", operation, governanceMode, payload, state}`
- **Result** `{task_id, producer: "x_deepmap", status, governanceMode, payload: {stages, gates, binding, blockedReasons, safeToProvision, approvalRequired}, evidence: [Artifact]}`
- **Artifact** `{artifact_id, type, uri, sha256}`
- **Events published:** `identity.inventory.normalized`, `oauth.propagation.built`, `surrogate.credential.scanned`,
  `surrogate.quarantined`, `audit.surrogates.built`, `governance.policy.applied`, `surrogates.dissociated`,
  `admin.objects.resolved`, `config.placeholders.sanitized`, `binding.classified`, `binding.executable-chain.detected`,
  `binding.bundle.sealed`, `binding.bundle.blocked`, `fixture.synthetic.generated`, `credential.anchors.extracted`,
  `credential.anchors.vaulted`, `credential.anchor.sealed`, `credential.quarantine.required`,
  `provisioning.plan.created`, `provisioning.approval.requested`, `simulation.completed`, `holon.run.completed`
- **Events consumed:** `manifest.changed` (re-run inventory + sanitize), `dataset.updated`, `model.updated`, `osq.pathway.classified`, `osq.directive.emitted`, `osq.directive.autoclosed`, `osq.m365.escalation_queued`, `osq.return.quarantine_disposition`, `osq.rfid.transit_updated`

## Output (every invocation)
1. Fill-in block with **verified and resolved values**, using stage 0's field names (`AGENT365_ENVIRONMENT_ID`,
   `ENTRA_CLIENT_ID`, `OAUTH_VAULT_REFERENCE_ID`, `TEAMS_MCP_REGISTRATION_ID/URL`, …).
2. Answer table: one row per requested field → value, status, authority, evidence, retrieved-at, blocker.
3. Artifacts produced (with SHA-256), gate classification, binding class, governance mode, and storage location for any
   credential-adjacent artifact.
4. Pending approvals and the next executable action, with the accountable admin role.
5. Explicit assumptions and unverified areas.


---

## Domain Expansion: `flex_logic_kitting` (SupplyWorks -> SAP -> HolonHubLive v2.6.0 -> HubCore -> RPA)

- **Bounded Contexts (14):** `order_entry`, `inventory_validation`, `availability_execution`, `kit_consolidation`, `flex_decisioning`, `peel_orchestration`, `unit_tracking`, `zstock_governance`, `shipment_coordination`, `customer_notification`, `pathway_bifurcation`, `return_quarantine_governance`, `dc_first_pick_governance`, `custom_blinds_marriage_staging`
- **DC Sites:** `TX03 (Flower Mound WM DA1)`, `TX77 (Mountain Creek F00/R00/S00)`, `TXK7 (Systemic Kit Shipping Point / DA KIT)`, `NJ22`, `GA02 -> GA07`, `IL30 -> IL31`, `CA20 -> CA25` (plus `FL14`, `WA09`, `AZ17`, `CO11`)
- **Systems:** `SAP (Direct API + TXK7/DA KIT + Bounded Signals)` -> `SupplyWorks` -> `HolonHubLive (:8900 / x_OSQ v2.6.0)` <-> `Stockopoly (:8181 / x_SLOT Space Axis)` <-> `HubCore (:8000 Air-Lock & Hybrid Outbox Relay)` <-> `QUIPU` / `Rust RFID` / `M365 Teams` / `Snowflake (1,841-SKU Analytical Export Only)` / `RPA`
- **DeepMap Entities (30):** `Plant`, `Order`, `Quote`, `FloorPlan`, `Kit`, `ParentSKU`, `ComponentSKU`, `UnitAllocation`, `InventoryPosition`, `ATPResult`, `CO09Position`, `ZSTOCKReport`, `AvailabilityCheck`, `FlexDecision`, `PeelEvent`, `CrossShipEvent`, `ShipmentEvent`, `NotificationEvent`, `ExceptionCase`, `SpatialAnchor`, `RfidTransitLeg`, `OutboxRelayEvent`, `PathwayClassification`, `EfferentDirective`, `ReturnQuarantineCase`, `ShippingPointTXK7`, `RouteDAKIT`, `ChildBinAllocation`, `ShadowLedgerEntry`, `CustomBlindMarriageBucket`
- **OSQ / Return / Campus Holon Candidates (16):** `order-intake-floorplan`, `inventory-availability`, `kit-eligibility`, `flex-decision`, `consolidation`, `peel-and-crossship`, `unit-allocation`, `zstock-protection`, `shipment-coordination`, `customer-notification`, `exception-management`, `pathway-bifurcation`, `efferent-directives`, `return-quarantine-governance`, `dc-first-pick-priority`, `shadow-pick-ledger-governance`
- **Dec 2 Dallas TX03/TX77 Bridge & Evidence (`v2.6.0`):** Segment 3 pivot replaces Virtual Locations with `TXK7` / `DA KIT` (`4d` kit LT, up to `2` split deliveries `TX3K+TXK7`, `TAKTC` reservation hook); Snowflake 1,841-SKU audit proves `98.11%` MRO vs `1.89%` Kit (`~52:1`) and `-17.84 pts` Line OTIF / `-3.67 pts` In-Full drop (`$3.61M` TX03 cascade, `880` High/Critical risk SKUs); `x_DC_Pick_Priority` (`TX03` `0-9` First-Pick before `TX77` `A-Z`, excluding `851/916/920/923/999/500-502`) & Stockopoly `x_SLOT` (`GAP-05` mandatory UOM/child bins + `GAP-15` HTTP `400` overpick guard + `CB-01..06` / `LL01` red-line).
- **Dual-Speed Cyber-Physical Pathways & M365 Tiering (`v2.5.0` / `v0.30.0`):** `CyberPhysicalPathwayRouter` classifies committed mutations and sensory floor scans across Reflexive Fast Path, Governed Owner Path, Analytical Export Path (`V10-DAT-003`), and M365 Human Escalation Tiers (`IMMEDIATE_CARD >= 0.85`, `SHIFT_DIGEST 0.65..0.85`, `LOG_ONLY < 0.65`), with closed-loop auto-closure on `RECEIPT_SCAN` / `PICK_COMPLETE_KNOCKOFF` and hybrid push+cursor outbox relay (`/api/v1/osq/outbox` -> `/api/v1/bus/relay`).
- **Current-State 9-Step Kitting Slide SOP (James Miller):**
  1. Start at Quote
  2. Convert Using Floor Plan
  3. Set Parent Quantity
  4. Build Order & Availability
  5. Handle Backordered Kits
  6. Confirm Delivery Setup
  7. Save/Reopen & Add Unit Number
  8. Daily ZSTOCK Review (**Golden Rule:** *Do NOT change future kits solely because stock looks short today*)
  9. Outbound Print Validation
- **SupplyWorks Code Discovery Targets (Jeff McGraw):** SAP integrations, ATP calculations, CO09 access logic, ZSTOCK reports, Kit setup routines, Plant assignment logic, Flex/peel logic, Shipment matching logic, Customer notification workflows, Hybrid Outbox Relay (`/api/v1/osq/outbox` -> `/api/v1/bus/relay`), and Stockopoly `ENU_METER_WORLD_V1` + Rust RFID auto-closure reuptake.
