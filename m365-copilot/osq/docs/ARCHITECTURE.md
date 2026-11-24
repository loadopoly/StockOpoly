# Osq Holon – Architecture and Registration

Version: **2.2.1** (patch; documentation only, no behavior change from 2.2.0)
Holon id: `x_osq` | Hub: HubCore kernel `x_hubcore` v1.0.15 | Manifest: `osq/holon.json`

## Diagram

```mermaid
flowchart TB
  subgraph L1["1. Multi-User Connected Browsers & Personas"]
    P1["Pricing & RP Ops Planner<br/>x_OSQ.html (/): Escalations, Emergency Brake, 26W Buckets"]
    P2["Customer (ROF Portal)<br/>x_CRM.html (/crm): Funnel, Budget, ROF, Staged Orders"]
    P3["FAR / RSR / NAM Seller<br/>8-Stage Funnel, LiDAR, MOG, CPQ Margin Workbench"]
    P4["Hub Admin<br/>Connectors, Changes, HubCore Manifests"]
  end
  subgraph L2["2. Dual-Transport Live Channel (:8900 + Browser Mesh)"]
    SRV["HTTP + SSE Server (:8900)<br/>Start-OsqLiveNetwork.ps1 / services/osq/<br/>GET /, /crm, /x_CRM.html | GET /api/v1/osq/stream, /state<br/>POST /api/v1/osq/mutate | POST /api/v1/osq/temp"]
    MESH["In-Browser Live Mesh<br/>BroadcastChannel('x_osq_live_v2')"]
  end
  subgraph L3["3. Synchronized Two-Tier Data Model (hub_workspace.json)"]
    TMP["Shared Ephemeral Temp Tier<br/>osq.shared.temp/v2<br/>Data/hub/temp/osq_live_temp.json<br/>activeSessions (45s TTL), entityLocks (120s/409),<br/>sharedDrafts, whatIfScratch, liveChatFeed (PI-16)"]
    REL["Relationally Static Tier<br/>osq.relational.static/v2<br/>Data/hub/osq_relational_store.json<br/>Accounts 360, 8-Stage Opps, Budgets, Item Master,<br/>Quotes/Floorplans, ForecastBatch + PM Handoff, Events"]
  end
  subgraph L4["4. Holon Hub (x_hubcore v1.0.15) & Marketplace"]
    HC["HubCore Kernel (:8000 Air-Lock)<br/>order -> osq-forecast-governance v2.2.0<br/>fulfill -> shared-marketplace v1.0.0"]
    QP["QUIPU Participant Worker (:7100)<br/>EMA Confidence, 70%+ Suppression,<br/>SKU Replacement & Lead-Time Sim"]
    GARD["Web3 GARD Marketplace (:8600)<br/>gard-shard/v2 | SiCi_SQRT(-1)<br/>Hub Internal + Shared Shards"]
  end
  P1 & P2 & P3 -->|"SSE push & validated POST"| SRV
  P1 & P2 & P3 & P4 -->|"Live UI state + persona"| MESH
  SRV -->|"Atomic JSON + TTL lock/presence"| TMP
  SRV -->|"Atomic JSON + CPQ rule validation"| REL
  SRV -->|"Forecast curation"| QP
  SRV -->|"Tokenization & shard sync"| GARD
  HC -->|"Routes order chain"| SRV
```

## Layers

### 1. Personas (browsers)
| Persona | Surface | Purpose |
|---|---|---|
| Pricing & RP Ops Planner | `x_OSQ.html` (`/`) | Escalations, Emergency Brake, 26-week buckets |
| Customer (ROF Portal) | `x_CRM.html` (`/crm`) | Funnel, budget, ROF, staged orders |
| FAR / RSR / NAM Seller | CRM workbench | 8-stage funnel, LiDAR, MOG, CPQ margin |
| Hub Admin | Admin views | Connectors, changes, HubCore manifests |

### 2. Dual-transport live channel (`:8900`)
- **HTTP + SSE server** (`holon/Start-OsqLiveNetwork.ps1`, `services/osq/`):
  `GET /`, `/crm`, `/x_CRM.html`; `GET /api/v1/osq/stream`, `/api/v1/osq/state`;
  `POST /api/v1/osq/mutate` (validated), `POST /api/v1/osq/temp`.
- **In-browser mesh**: `BroadcastChannel('x_osq_live_v2')` shares live UI state and persona across tabs.

### 3. Two-tier data model (`hub_workspace.json`)
| Tier | Schema | File | Contents |
|---|---|---|---|
| Shared ephemeral | `osq.shared.temp/v2` | `Data/hub/temp/osq_live_temp.json` | activeSessions (45s TTL), entityLocks (120s TTL, 409 on conflict), sharedDrafts, whatIfScratch, liveChatFeed (PI-16) |
| Relationally static | `osq.relational.static/v2` | `Data/hub/osq_relational_store.json` | Accounts 360, 8-stage opps, budgets, item master, quotes/floorplans, ForecastBatch + PM handoff, events |

Writes are atomic JSON. The temp tier enforces TTL locks and presence. The static tier enforces CPQ rule validation.

### 4. Holon Hub and marketplace
| Component | Port | Role |
|---|---|---|
| HubCore kernel (`x_hubcore` v1.0.15) | `:8000` | Air-lock. `order -> osq-forecast-governance v2.2.0`, `fulfill -> shared-marketplace v1.0.0` |
| QUIPU participant worker | `:7100` | EMA confidence, 70%+ over-forecast suppression, SKU replacement, lead-time simulation |
| Web3 GARD marketplace | `:8600` | `gard-shard/v2`, `SiCi_SQRT(-1)`, hub-internal and shared shards |

## Registration
- Manifest: `osq/holon.json` (holon id `x_osq`, entrypoint `holon/x_osq.py`, skill folder `skills/x-osq`).
- Registry: `hubcore/holons/registry.json`, one entry per `holon_id`, maintained by `osq/holon/Register-HolonHub.ps1`.
- Re-run `Register-HolonHub.ps1` after any manifest change to refresh `updatedAtUtc`.

## Change log
- **2.2.1** – Added this architecture document; bumped holon manifest and registry entry to 2.2.1.
- **2.2.0** – Live network (SSE + BroadcastChannel), two-tier data model, QUIPU worker, GARD shard sync.
