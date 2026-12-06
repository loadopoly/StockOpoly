# `x_APP_RECREATION.md`

## Open-Source Holonic Application Platform

**Project:** x_APP_RECREATION
**Edition:** Community / Open Source
**Architecture:** Local-first distributed holonic application platform
**License model:** Proposed Apache-2.0 for code, with separately licensed models/data
**Status:** Architecture plan
**Organizational dependency:** None

---

# 1. Purpose

`x_APP_RECREATION` is a vendor-neutral, organization-neutral recreation of the APP_RECREATION architectural concepts as a standalone open-source platform.

It is designed to allow an individual, development team, research organization, or enterprise to build interconnected applications as **Holons**.

Each Holon can operate independently while participating in a larger system.

Core design principles:

```text
local-first
modular
portable
observable
event-driven
API-first
model-agnostic
storage-agnostic
human-usable
machine-usable
offline-capable
federation-capable
```

Unlike the organizational APP_RECREATION design, `x_APP_RECREATION` contains **no assumptions about Astec policies, SharePoint structure, IT approval chains, CAB processes, company roles, or specific organizational identities**.

Deployment owners define their own authorization policies.

---

# 2. Fundamental architecture

```text
x_APP_RECREATION
│
┌────────────┴────────────┐
│ │
x_Hub x_Floor
│ │
Human Experience Operations UI
│ │
└────────────┬────────────┘
│
x_HubCore
│
┌───────────────┬────────┼────────┬───────────────┐
│ │ │ │ │
Holons Workers MESH Storage Connectors
│ │ │ │ │
└───────────────┴────────┼────────┴───────────────┘
│
Event Bus
│
┌───────────────┼────────────────┐
│ │ │
APIs SFTP External
Systems
```

`x_HubCore` is the coordination kernel.

It does not need to own every application function. Instead, it provides a standard mechanism through which independent Holons can:

- discover one another;
- advertise capabilities;
- exchange events;
- request work;
- receive results;
- expose state;
- exchange files;
- call models;
- interact with external systems.

---

# 3. Holonic model

A **Holon** is simultaneously:

1. an independently useful component; and
2. a participant in the larger x_APP ecosystem.

Examples:

```text
x_PFEP
x_MRP
x_BOM
x_OTD
x_OSQ
x_QMS
x_CC
x_EO
x_IFR
x_ProcessStudio
x_Wiki
x_WIP
x_QUIPU
x_SFTP
x_ERP
```

These names are example implementations.

The open-source platform itself does not require them.

---

# 4. Standard Holon manifest

Every Holon gets a machine-readable manifest.

Example:

```yaml
holon:
id: x_pfep
name: PFEP
version: 1.0.0

capabilities:
- part_lookup
- inventory_analysis
- material_planning

interfaces:
http: true
events: true
files: true

storage:
local: true
sqlite: true
parquet: true

dependencies:
- x_hubcore

permissions:
filesystem:
- ./data/pfep

network:
- none

events:
publishes:
- pfep.part.updated

consumes:
- inventory.updated
```

This makes architecture discovery automatic.

---

# 5. x_HubCore

`x_HubCore` becomes the primary runtime coordinator.

Responsibilities:

```text
service discovery
Holon registration
task routing
event routing
job state
capability discovery
plugin registration
storage abstraction
connector management
worker management
model routing
observability
configuration
```

It should not require a particular front end.

Possible clients include:

```text
browser
Electron
command line
REST API
Python SDK
JavaScript SDK
mobile client
automation worker
```

---

# 6. Core object model

The platform should use a small set of universal objects.

## Holon

```json
{
"holon_id": "x_pfep",
"version": "1.0.0",
"capabilities": []
}
```

## Task

```json
{
"task_id": "uuid",
"source": "x_hub",
"target": "x_pfep",
"operation": "analyze",
"payload": {},
"state": "queued"
}
```

## Result

```json
{
"task_id": "uuid",
"producer": "x_pfep",
"status": "completed",
"payload": {},
"evidence": []
}
```

## Event

```json
{
"event_id": "uuid",
"event_type": "inventory.updated",
"producer": "x_erp",
"timestamp": "...",
"payload": {}
}
```

## Artifact

```json
{
"artifact_id": "uuid",
"type": "dataset",
"uri": "...",
"sha256": "..."
}
```

---

# 7. Event architecture

Applications should not require direct knowledge of every other application.

Instead:

```text
ERP
│
└── inventory.updated
│
▼
Event Bus
┌─────┼─────┐
▼ ▼ ▼
PFEP MRP CC
```

Example events:

```text
inventory.updated
part.updated
supplier.updated
bom.changed
order.created
shortage.detected
quality.issue.created
cyclecount.completed
shipment.received
delivery.completed
model.updated
dataset.updated
```

This allows new Holons to subscribe without modifying existing applications.

---

# 8. Data architecture

Use several storage classes rather than forcing every workload into one database.

```text
x_DataLayer
│
┌─────────────┼─────────────┐
│ │ │
SQLite Parquet Files
│ │ │
transactional analytics artifacts
│ │ │
└─────────────┼─────────────┘
│
DuckDB
│
analytics
```

Recommended defaults:

### SQLite

Use for:

- application state;
- job state;
- relationships;
- configuration;
- small operational datasets.

### Parquet

Use for:

- historical datasets;
- large analytical tables;
- model-training data;
- event archives.

### DuckDB

Use as the embedded analytical engine across Parquet and local datasets.

### JSON

Use for:

- manifests;
- configurations;
- portable exports;
- application interchange.

---

# 9. Data ownership

Each Holon owns its authoritative internal state.

For example:

```text
x_PFEP
owns PFEP planning state

x_BOM
owns BOM relationship state

x_CC
owns count-workflow state

x_OTD
owns delivery-analysis state

x_OSQ
owns order, sales quote intake, forecast governance, and Blue Yonder / SAP reservation synchronization state
```

Cross-Holon communication occurs through:

```text
events
APIs
artifacts
tasks
```

rather than direct modification of another Holon's private database.

---

# 10. x_SFTP Holon

SFTP becomes a normal optional connector.

```text
x_HubCore
│
▼
x_SFTP
│
├── inbound
└── outbound
```

Example configuration:

```yaml
connector:
id: my_sftp

protocol: sftp

host: sftp.example.net
port: 22

authentication:
username_env: X_SFTP_USER
password_env: X_SFTP_PASSWORD
private_key_env: X_SFTP_PRIVATE_KEY

paths:
inbound: /inbound
outbound: /outbound

host_key:
fingerprint: configured-value
```

The open-source project does not encode organizational approval workflows.

However, secrets should still be runtime configuration rather than committed source material.

Common implementations could support:

```text
environment variables
Docker secrets
Kubernetes Secrets
HashiCorp Vault
Azure Key Vault
AWS Secrets Manager
1Password CLI
local encrypted keystore
```

These are implementation choices, not mandatory dependencies.

---

# 11. Connector framework

All external integrations should implement one interface.

Conceptually:

```python
class Connector:

def open(self):
...

def read(self, request):
...

def write(self, request):
...

def health(self):
...

def close(self):
...
```

Connector packages could include:

```text
x_connector_sftp
x_connector_rest
x_connector_sql
x_connector_postgres
x_connector_mssql
x_connector_oracle
x_connector_sharepoint
x_connector_graph
x_connector_s3
x_connector_azure_blob
```

The core remains independent of all of them.

---

# 12. ERP abstraction

Instead of hard-coding `erp_dbo`, introduce an ERP adapter interface:

```text
x_ERP
│
├── catalog
├── schema
├── query
├── extract
├── classify
├── report
└── optional mutation provider
```

Then individual adapters provide implementation-specific behavior:

```text
x_erp_sqlserver
x_erp_oracle
x_erp_syteline
x_erp_dynamics
x_erp_sap
x_erp_generic_odbc
```

Read and mutation capabilities should be declared separately.

For example:

```yaml
capabilities:

catalog:
enabled: true

query:
enabled: true

mutate:
enabled: false
```

That makes read-only deployments straightforward without preventing developers from implementing write-enabled adapters for systems they control.

---

# 13. Worker architecture

Workers become dynamically registered services.

```text
x_HubCore
│
Worker Bus
┌─────────┼─────────┐
│ │ │
Worker A Worker B Worker C
```

Workers publish capabilities:

```json
{
"worker_id": "forecast_worker",
"capabilities": [
"forecast",
"simulate",
"explain"
]
}
```

HubCore chooses a capable worker based upon configuration or routing rules.

---

# 14. Worker isolation

Open source does not mean unrestricted execution by default.

Workers should support selectable isolation backends:

```text
native process
Docker
Podman
gVisor
Kubernetes
WASM/WASI
remote worker
```

This is especially important once third-party plugins exist.

---

# 15. QUIPU

QUIPU becomes an optional intelligence Holon rather than a privileged control plane.

```text
x_HubCore
│
▼
x_QUIPU
│
├── inference
├── semantic representation
├── simulation
├── optimization
├── memory
└── model routing
```

Generic interface:

```json
{
"operation": "infer",
"model": "quipu",
"input": {},
"parameters": {}
}
```

Results are ordinary Holon results.

QUIPU therefore has no architectural need to become inseparable from HubCore.

---

# 15.1. x_OSQ: Order, Sales, Quote & Intelligent Forecast Governance Holon (`HolonHubLive` v2.5.0)

`x_OSQ` establishes an intelligent orchestration layer inside Holon Hub connecting upstream commercial quoting (`x_CRM`, CPQ, Salesforce, SAP) with `HolonHubLive` (`:8900`), `x_HubCore` Air-Lock (`:8000`), `Stockopoly` spatial metrology (`:8181`), downstream supply chain planning (Blue Yonder), and ERP execution (SAP material reservations and bounded UI signals).

```text
x_CRM / CPQ / Salesforce / Future Sources
                   │
                   ▼
       Stage 1: Intake Normalizer (Accepted-quote eligibility, SHA-256 split token hash)
                   │
                   ▼
       Stage 2: Direct SAP API Time-Phased QOH & Forecast Cleanser
         - Pulls availableAtDate [T+0..T+14] directly from SAP API (excludes 916 & past-due CO09 POs)
         - Snowflake strictly limited to analytical-export-only archives (no operational QOH loop)
                   │
                   ▼
       Stage 3: QUIPU Intelligence & Probabilistic Guardrail Worker
         - Confidence scoring (EMA calibration) + handwritten pallet/door note classifier (WIP & Cycle-Count risk)
         - 70%+ over-forecast suppression + 2σ@10d / 3σ@6d expedite surge guardrails + 5-day CSR early alerts
         - SKU replacement handling (no duplicate demand) + CTO scoring (roving stockpile / dropship SLA)
                   │
                   ▼
       Stage 4: Forecast & Physical Fulfillment Governance Gate
         - Unified Physical Inventory Marketplace (virtual warehouses strictly prohibited -> HTTP 400)
         - Weighted Greedy Dijkstra over traffic/population edges + consolidation differential & Emergency Brake
         - Same-Day Duplicate STO Guard (HTTP 409) & in-app Credit-Hold RDD adjustment
                   │
                   ▼
       Stage 5: Blue Yonder Transformation & IFR Auto-PO Engine
         - 26-week replenishment buckets W01-W26 + Modular BOM flattening (MOD-1..N)
         - Automated IFR replenishment POs + Cancel-to-PO-Reduction Receiving Quarantine (HOLD_ON_DOCK_FOR_VENDOR_RETURN)
                   │
                   ▼
       Stage 6: Integration Connectors, Rust RFID Telemetry & Bounded SAP Signals
         - Blue Yonder export & SAP Movement 261 + Stockopoly (:8181) bin coordinate / SAP GET verification
         - Open-source Rust RFID IS-* / CS-* tracking (`rust-rfid-open-tracker/v1`) updating Dijkstra EMA weights
         - Plant-centric Nodal SVG Map + IS/CS per-shipment chat channels + Printable Floor Kanban
         - Bounded SAP signals (PR_ADJUST, PO_ADJUST, QUOTE_RESERVE, PICK_COMPLETE_KNOCKOFF, RDD_CREDIT_SHIFT);
           RAW_INVENTORY_ADJUST strictly blocked (HTTP 403)
```

### Architectural Principles (`HolonHubLive` v2.5.0 & Cyber-Physical Fulfillment Suite):
1. **QUIPU is a participant Holon, not the control plane**: HubCore retains ownership of routing, governance, events, connectors, and observability; QUIPU classifies handwritten dock/pallet notes and evaluates statistical risk (`2σ@10d`, `3σ@6d`).
2. **Retire Snowflake operational pipeline & enforce direct SAP API time-phased QOH**: Snowflake is strictly `analytical-export-only`; `availableAtDate` comes directly from SAP API (accounting for reservations, storage 916 exclusions, in-transit STOs, and excluding past-due CO09 POs).
3. **Prohibit virtual warehouses (Unified Physical Inventory Marketplace)**: Virtual bins (`TX03-in-TX77` / `NJ22-in-PA50`) are blocked (`HTTP 400`) to prevent MRO backorder hijacking and fake AP/on-hand distortions; physical stock routes across DCs via Weighted Greedy Dijkstra with consolidation vs split-dropship differential and optional holding-cost upcharge.
4. **Tokenized split quotes, Modular BOMs & STO guardrails**: Parent quotes hash into SHA-256 `quoteTokenHash` tracking split regional sub-orders (`SO-<id>.0..k`); BOM components flatten by co-occurrence (`MOD-*`); duplicate `(orderId, stoCode, rdd)` STOs on the same day return `HTTP 409` without `supervisorOverride`; credit-hold RDD shifts adjust directly in-app.
5. **IFR Auto-PO, Cancel-to-Quarantine & Rust RFID feedback**: Routine replenishment POs generate automatically from IFR projections; cancellations flag `PO_REDUCTION_REQUIRED` and trigger `RECEIVING_QUARANTINE_RETURN` if inbound freight arrives unreduced; `rust-rfid-open-tracker/v1` events on `IS-*`/`CS-*` legs recalibrate Dijkstra edge weights via EMA (`alpha = 0.25`) while driving the live Nodal Map, `IS`/`CS` chat channels, and printable floor Kanban.
6. **Spatial & Bounded ERP Bridges**: `Stockopoly` (`:8181`) bin geometry reconciles with SAP storage location GET metadata; only bounded SAP signals are permitted (`RAW_INVENTORY_ADJUST` blocked with `HTTP 403`).

---

# 15.2. Cross-System Interaction Topology (`HolonHubLive` <-> `x_HubCore` <-> `x_QUIPU` <-> `Stockopoly` <-> `ERP`)

```text
  [Browser UI: x_OSQ / x_CRM / x_Hub]
     ├── Same-device UI hints only ──> BroadcastChannel('x_holonhub_live_v2')
     └── Offline-queued HTTP/SSE ────> HolonHubLive (:8900, Start-HolonHubLive.ps1 / services.osq)
                                          │
          ┌───────────────────────────────┼───────────────────────────────┐
          ▼                               ▼                               ▼
   [x_HubCore (:8000)]             [x_QUIPU (:7100)]               [Stockopoly (:8181)]
   • Air-Lock & Idempotency        • EMA Over-Forecast Cap         • Photogrammetry Bin Coords
   • Lease Fencing (409)           • Handwritten Note Classifier   • /api/v1/spatial/stockopoly-slot
   • GARD Trust Gate (:8600)       • 2σ/3σ Expedite & CTO Score      <-> SAP Storage Location GET
   • Node B Federated MESH                 │                               │
          │                               └───────────────┬───────────────┘
          ▼                                               ▼
   [SAP S/4HANA & Rust RFID]                       [Snowflake / DuckDB / Parquet]
   • Direct API Time-Phased QOH                    • Watermarked Snapshots Only
   • rust-rfid-open-tracker/v1 (IS/CS)             • Analytical Export / Read-Only Query
   • Bounded SAP Signals (RAW -> 403)                (Zero Operational Feedback to BY)
```

---

# 15.3. Dual-Speed Cyber-Physical Pathway Bus, M365 Escalation Tiering & 4-Tier Data I/O (v2.5.0)

In `holon-mesh/2.5`, `x_OSQ` (`v2.5.0`) operates as a **Dual-Speed Cyber-Physical Nervous System** separating sub-second physical reflex feedback from single-writer transactional governance and watermarked analytical exports:

1. **Afferent Sensory & Spatial Ingress:** Physical `rust-rfid-open-tracker/v1` events (`POST /api/v1/osq/rfid/event`) and `Stockopoly` (`:8181`) spatial slot reconciliations (`POST /api/v1/osq/stockopoly/slot-lookup`) bind `space` axis telemetry (`quipuSource: "stockopoly"`, `ENU_METER_WORLD_V1` precision anchors via `SpatialBridge.anchor_stockopoly_slot()`) and distill directly into HubCore's `IntakeForwarder.enqueue_distilled_telemetry()` without touching Tier-3 analytical stores.
2. **Bifurcated Pathway & M365 Escalation Router (`CyberPhysicalPathwayRouter`):**
   - `GET /api/v1/osq/pathways` and `GET /api/v1/osq/directives` classify every committed mutation and physical event across `REFLEXIVE_FAST_PATH`, `GOVERNED_OWNER_PATH`, `ANALYTICAL_EXPORT_PATH`, and `M365_ESCALATION_PATH`.
   - Operator notifications bifurcate strictly by severity: `IMMEDIATE_CARD` (`priority >= 0.85`, e.g., `3σ@6d` critical expedite surge or `RECEIVING_QUARANTINE_RETURN`), `SHIFT_DIGEST` (`0.65 <= priority < 0.85`, e.g., `2σ@10d` watch, bin geometry drift, PO reduction, QUIPU handwritten notes), and `LOG_ONLY` (`< 0.65`).
3. **Closed-Loop Physical Reuptake & 7th Chain (`Return`):**
   - Physical `RECEIPT_SCAN` (`rfid.event`) and `PICK_COMPLETE_KNOCKOFF` (`sap.signal`) automatically close matching open directives as `CLOSED_PHYSICAL_CONFIRMED` and fire `record_holon_reuptake_pulse()`, while `POST /api/v1/osq/directives/feedback` records explicit manual closure or acknowledgment.
   - `return-quarantine-governance` is registered as a dedicated 7th-chain (`return`) module governing receiving dock quarantines (`PO_REDUCTION_REQUIRED`, `HOLD_ON_DOCK_FOR_VENDOR_RETURN`).
4. **Hybrid Push + Durable Cursor Outbox Relay (`GET /api/v1/osq/outbox?sinceCursor=` -> `POST /api/v1/bus/relay`):**
   - Authoritative commits append to `osq_durable_outbox`, push non-blocking to HubCore when `HUBCORE_RELAY_URL` is configured, and remain replayable via durable `outbox_relay_cursor.json` cursor catch-up.

---

# 15.4. Consolidated Systems Dynamics Mermaid Diagram (`holon-mesh/2.5`)

```mermaid
flowchart TD
    subgraph Plane1["1. Plane 1: User Experience, Escalation & Cross-Device Access"]
        Personas["Operator Personas & Declarative Agent Skills\nPlanner | Customer Portal | Seller | Hub Admin\nx_osq v2.5.0 + x_deepmap v1.3.0"]
        BrowserShell["x_OSQ / x_CRM / x_Hub Browser Shell\nNodal SVG Map | Printable Floor Kanban | IS-* & CS-* Chat"]
        BCHints["BroadcastChannel('x_holonhub_live_v2')\nSame-device UI & persona hints ONLY (zero business state)"]
        OfflineQueue["Device-Local Pending Command Stock\nUncommitted offline queue; replays original idempotencyKey"]

        subgraph EscalationTiers["Efferent Human-in-the-Loop Escalation (CyberPhysicalPathwayRouter)"]
            TierImm["IMMEDIATE_CARD (priority >= 0.85)\n3-sigma@6d surge | RECEIVING_QUARANTINE_RETURN"]
            TierDig["SHIFT_DIGEST (0.65 <= priority < 0.85)\n2-sigma@10d watch | Bin drift | PO reduction | QUIPU note"]
            TierLog["LOG_ONLY (priority < 0.65)\nAudit trail only — zero notification fatigue"]
        end

        Personas -->|"Interact & review escalations"| BrowserShell
        BrowserShell <-->|"Local tab hints only"| BCHints
        BrowserShell -->|"Queue while offline"| OfflineQueue
    end

    subgraph ShopFloor["2. Afferent Physical Floor & Sub-50ms Reflexive Loops"]
        RfidEdge["Rust RFID Open Tracker (rust-rfid-open-tracker/v1)\nIS-* (internal STO) & CS-* (customer) ACTIVATE / RECEIPT_SCAN"]
        Stockopoly["Stockopoly Spatial Metrology (:8181)\n3D bay geometry -> ENU_METER_WORLD_V1 anchors"]
        PaperNotes["Physical Pallet & Dock Notes\nHandwritten floor exception tags"]
        ErpFloor["Direct ERP API & Bounded Signal Adapter\nTime-phased QOH [T+0..T+14] (excludes quarantined & past-due POs)\nRAW_INVENTORY_ADJUST -> HTTP 403 DENY"]

        ReflexFast["Reflexive Fast Path (<50ms Balancing Loops B1 & B2)\nB1: Dijkstra EMA edge recalibration (alpha = 0.25)\nB2: Physical auto-closure -> CLOSED_PHYSICAL_CONFIRMED\n+ record_holon_reuptake_pulse()"]

        RfidEdge -->|"POST /api/v1/osq/rfid/event"| ReflexFast
        Stockopoly -->|"POST /api/v1/osq/stockopoly/slot-lookup"| ReflexFast
        ErpFloor -->|"PICK_COMPLETE_KNOCKOFF"| ReflexFast
    end

    subgraph Plane2["3. Plane 2: Sovereign Node A (Home Node) — Control & 4-Tier Data Plane"]
        subgraph TrustBoundary["Marketplace Trust Gate (:8600) & External Fulfillment"]
            GardGate["Artifact & Physical DC Trust Gate\nVerifies signature, expiry, replayId (409), SHA-256 digest\nBlocks virtual warehouses (includeVirtual=true -> HTTP 400)"]
            FulfillAdapter["Authorized Fulfillment / ERP / SFTP Adapter\nSeparates artifact exchange from execution\nKNOWN_RESULT vs UNKNOWN_OUTCOME_HOLD"]
            GardGate -->|"Verified artifact only"| FulfillAdapter
        end

        subgraph HubCoreZone["x_HubCore Air-Lock & Coordination Kernel (:8000)"]
            AirLock["Air-Lock & Declarative Authz Policy\nScoped RS256 JWT | Secret-Refs Only (ENV/VAULT/SECRETREF)\nidempotencyKey -> requestHash (409) | Zero-secret audit"]
            RegLease["Capability Registry, Active Leases & x_DeepMap v1.3.0\nREGISTER / RENEW / REVOKE (503 + MESH withdraw on expiry)\nMarkov surrogate dissociation (S0..S4)"]
            HybridBus["Hybrid Outbox-to-HubCore Bus\nPOST /api/v1/bus/relay + pull_from_owner()\nDurable cursor: outbox_relay_cursor.json"]
            AirLock -->|"Authorized command / query"| RegLease
            AirLock -->|"WorkerOperator relay"| HybridBus
        end

        subgraph OwnerZone["HolonHubLive Single-Writer Owner & 7th Chain (:8900, x_OSQ v2.5.0)"]
            OwnerVal["Owner-Side Validation & Physical Heuristics\nexpectedRevision & fencingToken (409) | Same-Day Duplicate STO (409)\nFuture-Kit Preservation Rule | Weighted Greedy Dijkstra\nSHA-256 Split Quotes | Modular BOM | IFR Auto-PO"]
            ReturnChain["7th Chain (return): return-quarantine-governance\norder.cancel_reconcile -> PO_REDUCTION_REQUIRED\nUnreduced inbound -> HOLD_ON_DOCK_FOR_VENDOR_RETURN"]
            Tier1Sqlite[("Tier 1: Authoritative SQLite WAL\nosq.relational.static/v2 + revisions\ncommand_outcomes + osq_durable_outbox")]
            Tier2Temp[("Tier 2: Ephemeral SQLite Store\nosq.shared.temp/v2 (45s sessions,\n120s 409 locks, drafts, IS/CS chat)")]

            OwnerVal -->|"Cancel / unreduced freight"| ReturnChain
            OwnerVal -->|"Atomic single-writer commit"| Tier1Sqlite
            ReturnChain -->|"Quarantine state + outbox"| Tier1Sqlite
        end

        subgraph IntelData["Intelligence Loop (R1) & Analytical Tiers 3-4"]
            AnnealIntake["IntakeForwarder.enqueue_distilled_telemetry()\nquipuSource: 'stockopoly' / 'hubcore' | SpatialBridge anchor"]
            QuipuCore["x_QUIPU Participant Worker (:7100) + x_ModelGateway\nR1 Reinforcing Calibration: EMA 70%+ cap, note classifier,\n2-sigma@10d & 3-sigma@6d surge, CTO score, Process Studio"]
            Tier3Parquet[("Tier 3: Watermarked Parquet / DuckDB\nexport_watermarked_parquet()\nPOST /api/v1/dataplane/watermark")]
            Tier4Archive[("Tier 4: Planning & Analytical Archive\n26-week W01-W26 replenishment buckets\nAnalytical warehouse: export-only")]

            AnnealIntake -->|"Blind distilled telemetry"| QuipuCore
            Tier3Parquet -->|"Governed export"| Tier4Archive
        end
    end

    subgraph Plane3["4. Plane 3: Federated Peer Node B & MESH Protocol (holon-mesh/2.5)"]
        MeshGw["Node A <-> Node B Mutual-TLS MESH Gateway\nHELLO | Lease-scoped ADVERTISE | Sequential EXCHANGE\nDigest-verified watermark SNAPSHOT-PULL"]
        NodeBPeer["Node B x_HubCore & Local SQLite Store\nIndependent local grants; commits Node B-owned state only\nUnreachable Node A -> HTTP 202 PENDING_HOME_NODE\n(selfPromotedToOwner: false — never self-promotes)"]
        MeshGw <-->|"Durable peerInbox before ACK"| NodeBPeer
    end

    %% Cross-plane Systems Dynamics Flows & Feedback Loops
    BrowserShell -->|"Commands + idempotencyKey / SSE ?sinceCursor="| OwnerVal
    OfflineQueue -->|"Reconnect replay"| OwnerVal
    BrowserShell -->|"Collaboration locks & IS/CS chat"| Tier2Temp
    BrowserShell -->|"Scoped JWT requests"| AirLock

    PaperNotes -->|"POST /api/v1/osq/quipu/classify-note"| QuipuCore
    ErpFloor -->|"Direct API QOH [T+0..T+14]"| OwnerVal
    OwnerVal -->|"Bounded ERP signals (PR/PO/QUOTE_RESERVE/RDD)"| ErpFloor
    Stockopoly <-->|"POST /api/v1/spatial/stockopoly-slot"| AirLock

    ReflexFast -->|"EMA edge weights & auto-close directives"| Tier1Sqlite
    ReflexFast -->|"Sensory & spatial frames"| AnnealIntake

    Tier1Sqlite -->|"Non-blocking HUBCORE_RELAY_URL push"| HybridBus
    HybridBus -->|"Cursor catch-up GET /api/v1/osq/outbox?sinceCursor="| Tier1Sqlite
    HybridBus -->|"Distilled bus events"| AnnealIntake
    Tier1Sqlite -->|"Classify & route committed events"| EscalationTiers
    Tier1Sqlite -->|"Authoritative SSE replay"| BrowserShell

    TierImm & TierDig -->|"Immediate Card / Shift Digest"| Personas
    Personas -->|"POST /api/v1/osq/directives/feedback (Ack / Close)"| OwnerVal
    ReflexFast -.->|"B2 Closed-Loop Reuptake cancels stale alerts"| EscalationTiers

    QuipuCore -->|"R1 Calibrated confidence, note risk & 2s/3s bounds"| OwnerVal
    Tier1Sqlite -->|"Immutable snapshot watermark"| Tier3Parquet
    Tier3Parquet -->|"Read-only analytical features"| QuipuCore

    OwnerVal -->|"Validate physical allocation & shards"| GardGate
    FulfillAdapter -->|"Bounded connector outcome"| OwnerVal
    RegLease -->|"Active lease routes (withdraw on revoke/503)"| MeshGw
    Tier3Parquet -->|"Watermarked snapshot digest"| MeshGw
    NodeBPeer -.->|"Forward PENDING_HOME_NODE writes on reconnect"| AirLock
```

---

# 16. Model-provider abstraction

Add:

```text
x_ModelGateway
```

with adapters for implementations such as:

```text
llama.cpp
ONNX Runtime
Ollama
vLLM
Transformers
OpenAI-compatible APIs
Azure OpenAI-compatible deployments
custom QUIPU runtimes
```

The project remains model-neutral.

---

# 17. Local model mode

A developer should be able to operate the complete base system with no cloud dependency.

Example:

```text
Browser
│
x_Hub
│
x_HubCore
│
llama.cpp / ONNX
│
local model
```

Model selection should be resource-based.

Example profiles:

```yaml
model_profiles:

tiny:
memory_class: low

local:
memory_class: standard

gpu:
memory_class: accelerated

remote:
provider: configured
```

No particular model needs to be mandatory.

---

# 18. MESH

MESH provides multi-node federation.

```text
Node A Node B
HubCore HubCore
│ │
└──────── MESH ────────┘
```

Nodes advertise:

```text
identity
capabilities
models
Holons
dataset descriptors
protocol versions
```

A much larger topology becomes:

```text
MESH
┌─────┼─────┐
│ │ │
Node A Node B Node C
│ │ │
Holons Holons Holons
```

---

# 19. Federated learning

The platform can optionally support model artifact exchange without requiring centralized raw-data pooling.

Possible objects:

```text
model package
adapter weights
embeddings
feature schema
evaluation results
training metadata
dataset fingerprint
```

Every artifact receives:

```text
artifact ID
model ID
version
hash
origin
timestamp
metadata
```

The exchange mechanism remains pluggable.

---

# 20. x_WIP

WIP becomes operational task state.

States could be:

```text
NEW
QUEUED
ACTIVE
BLOCKED
REVIEW
DONE
FAILED
```

Example:

```json
{
"work_id": "uuid",
"holon": "x_pfep",
"state": "ACTIVE",
"owner": "worker:forecast",
"dependencies": []
}
```

---

# 21. x_Wiki

Wiki becomes durable reviewed knowledge.

Conceptual loop:

```text
WIP
│
▼
Result
│
▼
Review
│
▼
Wiki Candidate
│
▼
Knowledge
```

Wiki entries should retain:

```text
revision
source artifacts
creator
timestamp
references
superseded version
```

---

# 22. Process Studio

`x_ProcessStudio` provides reusable workflow definitions.

Example:

```yaml
process:
id: inventory_reconciliation

steps:

- holon: x_erp
operation: extract

- holon: x_pfep
operation: compare

- holon: x_cc
operation: reconcile

- holon: x_quipu
operation: analyze

- holon: x_wiki
operation: record
```

This turns application interactions into portable workflows.

---

# 23. ToolForge

ToolForge supplies reusable extensions.

A tool package should declare:

```text
name
version
runtime
inputs
outputs
permissions
dependencies
entry point
```

Example:

```yaml
tool:

id: geodesic_distance

runtime: python

entrypoint: distance.py

permissions:
network: false
filesystem: false
```

---

# 24. Provider Studio

Provider Studio configures external providers without modifying application code.

Provider categories:

```text
AI
database
ERP
object storage
SFTP
REST
messaging
analytics
```

Configuration lives independently from the Holons using it.

---

# 25. Plugin architecture

Plugins should be installable as packages.

Proposed structure:

```text
plugins/
connector/
model/
holon/
worker/
storage/
visualization/
workflow/
```

Plugin manifest:

```yaml
plugin:

id: example

version: 1.2.0

type: connector

entrypoint: plugin.py

capabilities:
- read
- write
```

---

# 26. Capability registry

Everything exposed to another component becomes discoverable.

```text
GET /capabilities
```

Conceptual response:

```json
{
"holons": [
{
"id": "x_pfep",
"capabilities": [
"part_lookup",
"inventory_analysis"
]
}
]
}
```

This eliminates hard-coded interapplication dependencies.

---

# 27. API layout

Proposed API:

```text
/api/v1/holons
/api/v1/tasks
/api/v1/results
/api/v1/events
/api/v1/artifacts
/api/v1/workers
/api/v1/models
/api/v1/connectors
/api/v1/workflows
/api/v1/storage
/api/v1/system
```

WebSocket or Server-Sent Events can provide real-time event delivery.

---

# 28. SDKs

Initial SDK targets:

```text
Python
TypeScript
```

Later:

```text
C#
Rust
Go
Java
```

Basic Python interaction might look like:

```python
hub = XHubClient()

task = hub.submit(
holon="x_pfep",
operation="analyze",
payload=data
)

result = hub.wait(task.id)
```

The same object contract should work across languages.

---

# 29. Command line

Proposed CLI:

```text
xapp init
xapp start
xapp stop

xapp holon list
xapp holon install

xapp worker list

xapp connector list
xapp connector test

xapp model list

xapp task submit
xapp task status

xapp mesh peers

xapp doctor
```

---

# 30. Repository layout

```text
x_APP_RECREATION/
│
├── apps/
│ ├── hub/
│ └── floor/
│
├── core/
│ ├── hubcore/
│ ├── bus/
│ ├── tasks/
│ ├── events/
│ └── registry/
│
├── holons/
│
├── workers/
│
├── connectors/
│ ├── sftp/
│ ├── sql/
│ ├── rest/
│ └── storage/
│
├── models/
│ ├── gateway/
│ └── quipu/
│
├── mesh/
│
├── storage/
│
├── workflows/
│
├── sdk/
│ ├── python/
│ └── typescript/
│
├── cli/
│
├── tests/
│
├── examples/
│
├── docs/
│
├── docker/
│
├── pyproject.toml
├── package.json
├── LICENSE
└── README.md
```

---

# 31. Deployment profiles

Rather than one deployment model, supply several.

### Profile A: Single-user local

```text
Browser
Hub
HubCore
SQLite
DuckDB
local Holons
```

### Profile B: Developer

```text
Hub
HubCore
PostgreSQL
workers
QUIPU
SFTP
Developer tools
```

### Profile C: Containerized

```text
Docker Compose
├ Hub
├ HubCore
├ Worker
├ QUIPU
├ PostgreSQL
└ connector services
```

### Profile D: Distributed

```text
Kubernetes
│
HubCore replicas
│
Event broker
│
distributed workers
│
MESH nodes
```

---

# 32. Observability

Use conventional open-source observability interfaces.

Good default standards include:

```text
OpenTelemetry
structured JSON logs
Prometheus-compatible metrics
distributed trace IDs
health/readiness endpoints
```

Every task should carry:

```text
task_id
trace_id
parent_id
Holon ID
worker ID
start
finish
status
```

---

# 33. Security model

Removing organizational guardrails **does not require removing technical security boundaries**.

Instead, security becomes deployment-owner configurable.

Core security features should include:

```text
authentication providers
role/capability permissions
connector-level permissions
filesystem scoping
network scoping
secret references
plugin isolation
artifact hashing
signed packages
dependency scanning
audit logging
```

A local developer could run a permissive configuration on their own machine.

A company could layer its own controls over exactly the same software.

---

# 34. Permission profiles

Example profiles:

```text
sandbox
developer
operator
restricted
custom
```

A developer configuration might allow:

```yaml
permissions:

filesystem:
read:
- ./data

write:
- ./workspace

network:
allow:
- localhost
- configured_connectors

processes:
allowed: true
```

The important change is that this is configured by the **deployment owner**, rather than hard-coded to a particular organization's governance structure.

---

# 35. Secrets

Use references:

```text
${X_SFTP_PASSWORD}
${DATABASE_PASSWORD}
${MODEL_API_KEY}
```

not literal secret material.

That is ordinary portable application engineering, rather than an organizational restriction.

Developers can choose the provider:

```text
.env for disposable local development
Docker secrets
Kubernetes Secrets
Vault
Azure Key Vault
AWS Secrets Manager
other plugin
```

`.env` files containing secrets should remain outside version control.

---

# 36. Testing

The repository should have distinct suites:

```text
unit/
integration/
contract/
connector/
Holon/
model/
mesh/
workflow/
security/
e2e/
```

Especially important are contract tests.

Every Holon should pass the same baseline:

```text
registration
discovery
task submission
result return
error contract
event publication
shutdown
version negotiation
```

---

# 37. SFTP integration tests

The open-source SFTP connector should have containerized integration tests using an isolated test server.

Test:

```text
password authentication
key authentication
host-key verification
upload
download
hash verification
path restrictions
connection failure
bad credentials
incorrect host key
interrupted transfer
retry behavior
duplicate transfer
```

Secrets used by the test harness should be disposable test values generated specifically for the test environment.

---

# 38. Release engineering

GitHub or GitLab could supply the open-source release pipeline.

Conceptual flow:

```text
commit
↓
lint
↓
unit tests
↓
contract tests
↓
integration tests
↓
dependency/security scan
↓
build
↓
package
↓
sign
↓
release
```

Possible release artifacts:

```text
Python wheels
npm packages
container images
desktop package
source archive
SBOM
checksums
signatures
```

---

# 39. Versioning

Use semantic versioning:

```text
MAJOR.MINOR.PATCH
```

Example:

```text
1.0.0
1.1.0
1.1.1
2.0.0
```

Holons version independently.

Protocol compatibility should therefore be declared explicitly.

---

# 40. Project governance

Although there are no organizational guardrails, an open-source project still benefits from project governance.

Repository files:

```text
LICENSE
README.md
CONTRIBUTING.md
CODE_OF_CONDUCT.md
SECURITY.md
ARCHITECTURE.md
CHANGELOG.md
ROADMAP.md
```

These govern contributions to the project, not deployment-owner authority.

---

# 41. Contribution model

```text
Contributor
│
▼
Pull Request
│
▼
CI
│
▼
Review
│
▼
Maintainer Merge
│
▼
Release
```

Third-party Holons need not enter the core repository.

They can remain independent packages.

---

# 42. Marketplace

A future registry could publish:

```text
Holons
workers
connectors
models
workflows
visualizations
```

Conceptually:

```text
x Registry
│
├── x-pfep
├── x-sftp
├── x-quipu
├── x-oracle
├── x-sqlserver
└── community packages
```

Registry installation should still preserve:

```text
package signature
hash
publisher
permissions requested
version
dependencies
```

---

# 43. What changes from APP_RECREATION

The open-source fork intentionally removes organizationally specific control assumptions.

### Removed from the core architecture

```text
Astec-specific policy enforcement
IT505 dependencies
IT560 dependencies
IT561 dependencies
IT585 dependencies
IT600 dependencies
IT620 dependencies
IT625 dependencies
IT690 dependencies

CAB-specific workflow
company-specific approval identities
organizational persona binding
SharePoint-specific authority
company-specific site paths
mandatory HELD semantics
Astec-specific release authority
corporate role names
enterprise-specific deployment assumptions
```

### Retained as engineering capabilities

```text
auditability
artifact hashes
task provenance
secret references
least-privilege support
sandboxing
worker isolation
host-key verification
dependency tracking
versioning
test evidence
rollback capability
observability
plugin permissions
```

The latter are useful properties of the software itself, regardless of who deploys it.

---

# 44. Most important architectural change

The fundamental separation becomes:

```text
OPEN-SOURCE CORE
│
┌─────────────┼─────────────┐
│ │ │
mechanism contracts security
│ │ │
└─────────────┼─────────────┘
│
DEPLOYMENT POLICY
│
supplied by the operator
```

Therefore:

> **x_APP_RECREATION supplies capabilities. The deployment owner supplies authority.**

That is a much cleaner open-source boundary.

---

# 45. Target ecosystem

The eventual architecture becomes:

```text
x_Hub
│
x_HubCore
│
┌─────────────────┼──────────────────┐
│ │ │
Holons Workers Connectors
│ │ │
┌─────┼─────┐ ┌────┼────┐ ┌─────┼─────┐
│ │ │ │ │ │ │ │ │
PFEP MRP OTD AI Sim ETL SFTP SQL REST
│ │ │ │ │ │ │ │ │
└─────┴─────┴──────┴────┴────┴──────┴─────┴─────┘
│
MESH
│
┌────────┼────────┐
│ │ │
Node A Node B Node C
```

QUIPU is one intelligence provider inside this system, not the system itself.

SFTP is one transport provider.

ERP is one data-provider family.

PFEP, MRP, OTD, BOM, CC, OSQ, QMS, E&O, IFR, and Process Studio are domain Holons.

HubCore provides the common nervous system connecting all of them.

---

# 46. Development sequence

I would build the open-source fork in this order:

### Phase 1: Kernel

```text
x_HubCore
Holon manifest
task protocol
result protocol
event protocol
artifact protocol
SQLite state
Python SDK
REST API
```

### Phase 2: Reference Holons

```text
x_WIP
x_Wiki
x_PFEP reference implementation
```

### Phase 3: Connectors

```text
SFTP
REST
SQL
filesystem
Parquet
```

### Phase 4: Intelligence

```text
x_ModelGateway
local inference
QUIPU adapter
worker framework
```

### Phase 5: Data layer

```text
DuckDB
Parquet
artifact catalog
dataset lineage
```

### Phase 6: Workflow

```text
Process Studio
workflow manifests
cross-Holon orchestration
```

### Phase 7: Federation

```text
MESH
node discovery
capability exchange
artifact exchange
model-package exchange
```

### Phase 8: Ecosystem

```text
plugin SDK
package signing
registry
community Holons
community connectors
community workers
```

---

# 47. Definition of v1.0

I would call `x_APP_RECREATION 1.0` complete when a clean machine can:

1. Install the platform.
2. Start HubCore.
3. Open x_Hub.
4. Discover installed Holons.
5. Submit a task.
6. Route it to a Holon or worker.
7. Persist its state.
8. Produce an artifact.
9. Publish an event.
10. Trigger another Holon from that event.
11. Query the artifact with DuckDB where appropriate.
12. Connect to an isolated SFTP test endpoint.
13. Invoke a configured local model.
14. Invoke QUIPU through the same model/worker contracts.
15. Execute a multi-Holon workflow.
16. Export the resulting evidence/provenance graph.
17. Restart without losing durable state.
18. Add another Holon without modifying HubCore.

That last requirement is especially important.

**If adding a new Holon requires editing HubCore every time, the holonic architecture has failed.**

---

## Final architecture principle

The original APP_RECREATION idea then becomes considerably more general:

```text
APP_RECREATION
↓
organization-specific system
↓
x_APP_RECREATION
↓
open protocol + runtime
↓
Holons + Workers + Connectors + Models
↓
MESH
↓
federated application ecosystem
```
