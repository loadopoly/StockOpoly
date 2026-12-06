# DeepWork Completed Master Map — Relational Structure, Folder Topology & End-to-End Process

Unified master reference covering all **34 verified SharePoint MCP screenshots**, **6 upstream SharePoint/OneDrive domains**, **10 upstream library/subfolder locations**, **4 mapped Graph Drive IDs**, **3 destination folder hierarchy nodes**, **Desktop Commander MCP**, **6-Expert DeepWork Sparse MoE + Autonomous Tool-Forge**, and **Copilot Studio `HubCore` / M365 Copilot BizChat**.

---

## 1. Completed End-to-End Master Architecture & Folder Map (`flowchart LR`)

```mermaid
flowchart LR
    subgraph Upstream["1. Upstream SharePoint & OneDrive Sources (6 Domains / 10 Locations / 4 Drives)"]
        subgraph DCOPS["sites/fm-ops-dcops (Drive: b!qr153R5IrEisSg...VNeFQiq)"]
            U1["Shared Documents / FastBreak - Process Documentation /\nERP to SAP Conversion\n(fileId: 01FAFPJGBHIKWTNYDVZ5ELP26LMXVF7PLR)"]
            U2["Doc-ID Library (_layouts/15/Doc.aspx)\n(STO Exec Deck, Morning Ops Roadmap,\nSCD CentralOps, 2.2.2026 Portfolio Kick-off*)"]
        end

        subgraph PCOEH["sites/hds-cto-pcoeh (Drive: b!9wsDK4TpokW_dx...adtaJrpl)"]
            U3["Shared Documents\n(Supply Chain SLA Bottlenecks & Exec Summary PDFs)"]
            U4["Operational Standards / Roles and Responsibilities\n(Product Roles Operating Model.pdf)"]
            U5["Quarterly Planning\n(Role Guide v7 2.pdf | fileId: 01RDPVGN...JSVYA)"]
            U6["Doc-ID Library (_layouts/15/Doc.aspx)\n(3 Quarterly Planning XLSX + Q4 2026 / Q1 2027 PPTX)"]
        end

        subgraph PTE["teams/hds-cto-pte"]
            U7["Shared Documents / Commercial Channel / Sales Readiness /\n04. Weekly Transition Prep Calls / Wave 5 Calls\n(05. Wave 5 Supply Chain & Fullfillment.pdf*)"]
        end

        subgraph SEPS["teams/hds-sales-seps"]
            U8["Doc-ID Library (_layouts/15/Doc.aspx)\n(Supply Chain - Art Hernandez.pptx)"]
        end

        subgraph OD["hdsupplyinc-my/personal/nicole_wilson_hdsupply_com"]
            U9["Personal OneDrive Doc-ID Library\n(Supply Chain HR Org Charts_December2026.pptx)"]
        end

        subgraph SAPSEC["teams/hds-infosec-sapsec (Drive: b!I5HS3IH6SU2wBby...BME1mq9)"]
            U10["SAP Security Drive (4 DriveItem IDs + 5 URL routes)\n(01XRE5WR3RQ...7GX | ...OXVV | ...O6LM | ...5RMJ)\nS4 Role Opt, SailPoint-GRC, TMS-GRC, SCM Design, Project Plan"]
        end
    end

    subgraph DestLib["2. Destination SharePoint Library (b!koCaBBlJnUKxad1-..._mqmvQu)"]
        D0["Copilot (Parent Root)\nparentFolderId: 013SXOB3AJ4IBZNIUMSNFYS7KKJ4QYJ724"]
        D1["Analyst Lead Handoff Artifacts\ndestinationFolderId: 013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ\n(14 URL Manifest Routes)"]
        D2["ERP (Child Subfolder)\ndestinationFolderId: 013SXOB3CMC67EF26FDBH34L7YEXSUSNAN\n(10 URL + 8 DriveItem Copy Routes)"]
        D0 --> D1
        D1 -->|"Folder Hierarchy"| D2
        D1 -.->|"Intra-Drive sp_copy_drive_item\n(013SXOB3AKG3...WC4C & 013SXOB3DYVA...PK73)"| D2
    end

    subgraph Workstation["3. Local Workstation & Antigravity DeepWork MoE"]
        L1["OneDrive Sync Bridge\nDocuments/Copilot/Analyst Lead Handoff Artifacts\n+ ERP Subfolder + EPMO - VAS Initiatives"]
        M1["deepwork-sharepoint-moe MCP\n(12 Core + Hot-Loaded Forged Tools)"]
        M2["desktop-commander MCP\n(10 Guarded Local File/Search/Shell Tools)"]
        MOE["6-Expert Sparse MoE + Tool-Forge\n(bizchat | sharepoint | desktop-commander |\ndata-archaeologist | tool-forge | verifier-governor)"]
        GOV["Governance Hooks (hooks.json)\nPreToolUse / PostToolUse -> agentic_audit.jsonl"]
        L1 <--> M1
        L1 <--> M2
        M1 & M2 <--> MOE
        GOV -.->|"allow / ask / deny"| M1 & M2
    end

    subgraph CopilotLayer["4. M365 Copilot & Copilot Studio Layer"]
        CS["Copilot Studio: HubCore\n(Claude Fable 5.2 + Memory + Skills:\nm365-copilot, sharepoint-connector, moe-router)"]
        BIZ["M365 Copilot BizChat & Teams\n(Work IQ + Declarative Agent Grounding)"]
        CS <-->|"Channels: Teams & M365 Copilot"| BIZ
    end

    U1 -->|"Cross-Drive + URL"| D2
    U2 -->|"4 PPTX (URL)"| D1
    U2 -->|"Portfolio Kick-off*"| D2
    U3 -->|"2 SLA PDFs (URL)"| D1
    U4 -->|"Operating Model PDF (URL)"| D2
    U5 -->|"Cross-Drive + URL"| D2
    U6 -->|"5 Planning XLSX/PPTX (URL)"| D1
    U7 -->|"Wave 5 PDF*"| D1
    U7 -->|"Wave 5 PDF*"| D2
    U8 -->|"1 Exec PPTX (URL)"| D1
    U9 -->|"1 HR Org PPTX (URL)"| D1
    U10 -->|"4 Cross-Drive + 5 URL"| D2

    D1 & D2 -.->|"OneDrive Sync / Graph API"| L1
    D1 & D2 <-->|"Knowledge Grounding + SharePoint MCP"| CS
    M1 -.->|"RemoteMCPServer (ai-plugin.json)"| CS
```

> `*` **Cross-Domain Bridge Artifacts** (mapped to both `Analyst Lead Handoff Artifacts` and `ERP`):
> - `05. Wave 5 Supply Chain & Fullfillment.pdf` (`teams/hds-cto-pte` → `Wave 5 Calls`)
> - `2.2.2026_Supply Chain 2026 Strategic Portfolio Kick-off.pptx` (`sites/fm-ops-dcops`)

---

## 2. Relational Entity Structure (`erDiagram`)

```mermaid
erDiagram
    SHAREPOINT_TENANT ||--o{ SOURCE_SITE : "hosts (6 domains)"
    SOURCE_SITE ||--o{ SOURCE_DRIVE : "exposes sourcedoclibid (4 drives)"
    SOURCE_SITE ||--o{ SOURCE_FOLDER_LOCATION : "contains libraries and subfolders (10 locations)"
    SHAREPOINT_TENANT ||--|| DOCUMENT_LIBRARY : "contains destination drive"
    DOCUMENT_LIBRARY ||--o{ FOLDER_NODE : "organizes (3 hierarchy nodes)"
    FOLDER_NODE ||--o{ FOLDER_NODE : "parentFolderId -> destinationFolderId"
    SOURCE_FOLDER_LOCATION ||--o{ URL_COPY_ROUTE : "sp_upload_from_url (24 routes)"
    SOURCE_DRIVE ||--o{ DRIVEITEM_COPY_ROUTE : "sp_copy_drive_item (8 routes)"
    FOLDER_NODE ||--o{ URL_COPY_ROUTE : "receives via destinationFolderId"
    FOLDER_NODE ||--o{ DRIVEITEM_COPY_ROUTE : "receives via destfolderid"
    URL_COPY_ROUTE ||--|| ASYNC_OPERATION : "emits verbatim operationToken"
    DRIVEITEM_COPY_ROUTE ||--|| ASYNC_OPERATION : "emits verbatim operationToken"
    FOLDER_NODE ||--o{ LOCAL_SYNC_FOLDER : "mirrors to workstation"
    LOCAL_SYNC_FOLDER ||--o{ ARTIFACT_FILE : "stores synced copy"
    COPILOT_STUDIO_AGENT ||--o{ FOLDER_NODE : "grounds via Knowledge and MCP"
    COPILOT_STUDIO_AGENT ||--|| BIZCHAT_CHANNEL : "publishes to Teams and M365 Copilot"
    MOE_ROUTER ||--o{ MOE_EXPERT : "sparsely activates (6 experts)"
    MOE_EXPERT ||--o{ MCP_TOOL : "invokes"
    ARTIFACT_FILE ||--o{ FORGED_TOOL : "profiles and synthesizes"
    FORGED_TOOL ||--|| ANTIGRAVITY_SKILL : "generates SKILL.md"
    MCP_TOOL ||--o{ GOVERNANCE_AUDIT : "gated by PreToolUse/PostToolUse"

    SHAREPOINT_TENANT {
        string tenantHost "hdsupplyinc.sharepoint.com"
        string personalHost "hdsupplyinc-my.sharepoint.com"
    }
    SOURCE_SITE {
        string id PK "6 SharePoint and OneDrive domains"
        string siteUrl
    }
    SOURCE_DRIVE {
        string sourcedoclibid PK "b!qr15...FQiq | b!I5HS...1mq9 | b!9wsD...Jrpl | b!koCa...mqmvQu"
        string copyMode "cross-drive | intra-drive"
    }
    SOURCE_FOLDER_LOCATION {
        string id PK "10 distinct upstream libraries/subfolders"
        string libraryOrPath
    }
    DOCUMENT_LIBRARY {
        string documentLibraryId PK "b!koCaBBlJnUKxad1-bJ8sN1DU8FayxqxKhwQBSzNxasdtOoBUZnZETbU1u_mqmvQu"
    }
    FOLDER_NODE {
        string destinationFolderId PK "013SXOB3...QYJ724 | 013SXOB3...GANGZ | 013SXOB3...SUSNAN"
        string parentFolderId FK
        string folderName "Copilot | Analyst Lead Handoff Artifacts | ERP"
    }
    URL_COPY_ROUTE {
        string sourceUrl
        string filename
        string targetConnection FK
    }
    DRIVEITEM_COPY_ROUTE {
        string sourcedoclibid FK
        string sourcefileid PK
        string destdoclibid FK
        string destfolderid FK
        string copyMode "cross-drive | intra-drive"
    }
    ASYNC_OPERATION {
        string operationToken PK "verbatim character-for-character"
        string status "queued | inProgress | completed"
    }
    LOCAL_SYNC_FOLDER {
        string localSyncPath PK
        bool desktopCommanderAllowed
    }
    ARTIFACT_FILE {
        string filename
        string extension ".pptx | .xlsx | .docx | .pdf"
    }
    COPILOT_STUDIO_AGENT {
        string name "HubCore"
        string model "Claude Fable 5.2"
        bool memoryEnabled "true"
    }
    BIZCHAT_CHANNEL {
        string surface "Teams and M365 Copilot BizChat"
        string manifest "m365-copilot/declarativeAgent.json"
    }
    MOE_EXPERT {
        string id PK "6 specialist skills"
    }
    FORGED_TOOL {
        string name PK
        string manifestPath "tools/forged/<name>.json"
        bool astVerified
    }
    GOVERNANCE_AUDIT {
        string decision "allow | ask | deny"
        string logFile "logs/agentic_audit.jsonl"
    }
```

---

## 3. Dual-Pathway Operational Process Map (`flowchart TD`)

```mermaid
flowchart TD
    A["1. BizChat / Work IQ / Copilot Studio HubCore Query"] --> B["2. Cross-Site SharePoint Discovery\n(6 Domains / 10 Folder Locations / 4 Mapped Drives)"]
    B --> C1["3A. URL-Based Async Copy\nsp_upload_from_url\n(sourceUrl -> Library + destinationFolderId)"]
    B --> C2["3B. Cross-Drive / Intra-Drive Async Copy\nsp_copy_drive_item\n(sourcedoclibid + sourcefileid -> destdoclibid + destfolderid)"]
    C1 --> D["4. Poll Verbatim Status\nsp_check_operation_status / CheckOperationStatus\n(character-for-character unmodified operationToken)"]
    C2 --> D
    D --> E{"Copy Completed?"}
    E -- "In Progress" --> D
    E -- "Completed" --> F["5. Local Sync & Desktop Commander MCP\n(list_directory, start_search, read_file, edit_block, start_process)"]
    F --> G["6. Data Archaeology Expert\n(moe_profile_data + sp_read_artifact\non XLSX, PPTX, DOCX, PDF)"]
    G --> H{"Repeatable Tool Needed?"}
    H -- "Yes" --> I["7. Tool-Forge Expert\n(moe_forge_tool -> tools/forged/*.ps1 + .json + SKILL.md)"]
    I --> J["8. Governance & AST Safety Gate\n(PreToolUse hook + PowerShell AST check\n+ hot reload into MCP)"]
    J --> K["9. Verifier-Governor Expert\n(Smoke-test + verify_deepwork.ps1\n+ logs/agentic_audit.jsonl)"]
    H -- "No" --> K
    K --> L["10. Publish Handoff Artifact\nsp_write_artifact -> Analyst Lead Handoff Artifacts / ERP"]
    L --> M["11. Live Grounding in Copilot Studio HubCore & M365 Copilot BizChat\n(Teams, Outlook, Word, PowerPoint, Work IQ)"]
```

---

## 4. Complete ID & Folder Mapping Reference

### A. Destination Folder Hierarchy (Library: `b!koCaBBlJnUKxad1-bJ8sN1DU8FayxqxKhwQBSzNxasdtOoBUZnZETbU1u_mqmvQu`)
| Level | Connection Key | Folder Name | `parentFolderId` | `destinationFolderId` | Routes Mapped |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Root | *(Parent)* | `Copilot` | `root` | `013SXOB3AJ4IBZNIUMSNFYS7KKJ4QYJ724` | — |
| Level 1 | `analyst-lead-handoff-artifacts` | `Analyst Lead Handoff Artifacts` | `013SXOB3AJ4IBZNIUMSNFYS7KKJ4QYJ724` | `013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ` | 14 URL routes |
| Level 2 | `analyst-lead-handoff-erp` | `ERP` | `013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ` | `013SXOB3CMC67EF26FDBH34L7YEXSUSNAN` | 10 URL + 8 DriveItem routes |

### B. Mapped Source Drives (`sourcedoclibid` — 8 DriveItem Copy Routes)
| Source Site / Scope | `sourcedoclibid` | Copy Mode | `sourcefileid`(s) | Target Folder |
| :--- | :--- | :--- | :--- | :--- |
| `sites/fm-ops-dcops` | `b!qr153R5IrEisSgAeWy3GHsYkzQuQEfBBp3PTicxH2m8SNx1XRg_7Tav34VNeFQiq` | `cross-drive` | `01FAFPJGBHIKWTNYDVZ5ELP26LMXVF7PLR` | `ERP` (`...SUSNAN`) |
| `teams/hds-infosec-sapsec` | `b!I5HS3IH6SU2wBbyTMLAv26wTgmJ6f4ZOks5IbETOS6yBIEYujSoPQIxRmBME1mq9` | `cross-drive` | `01XRE5WR3RQXAJFNLKEVBZJ5XFDA7JV7GX`, `01XRE5WRYZBD3CDZK44REJIQ5Q2J4DOXVV`, `01XRE5WRYVAMMBTXV3CBHKHW4CO7ACO6LM`, `01XRE5WRZYD7UZ3CHM4VBYDAC63VLU5RMJ` | `ERP` (`...SUSNAN`) |
| `sites/hds-cto-pcoeh` | `b!9wsDK4TpokW_dx33Z9HQ6p4iszXv4uJEmrYsQOVoS-vAlrAS_sIURrq_adtaJrpl` | `cross-drive` | `01RDPVGNXVYVEYW6GFN5EIZHJHMOGJSVYA` | `ERP` (`...SUSNAN`) |
| `Analyst Lead Handoff Artifacts` → `ERP` | `b!koCaBBlJnUKxad1-bJ8sN1DU8FayxqxKhwQBSzNxasdtOoBUZnZETbU1u_mqmvQu` | `intra-drive` | `013SXOB3AKG3RQF47HINH3NI3AMFA4WC4C`, `013SXOB3DYVABXK3OSXRHIGHVKBPDVPK73` | `ERP` (`...SUSNAN`) |

### C. All 10 Upstream Folder Locations & 24 URL Accumulation Routes
| # | Source Site / Domain | Exact Upstream Library / Subfolder | Target Destination Folder | Mapped Files |
| :--- | :--- | :--- | :--- | :--- |
| 1 | `sites/fm-ops-dcops` | `Shared Documents/FastBreak - Process Documentation/ERP to SAP Conversion` | `ERP` (`...SUSNAN`) | `Process Map ERP-SAP Conversion_082925.pdf` |
| 2 | `sites/fm-ops-dcops` | `_layouts/15/Doc.aspx` (Doc-ID Library) | `Analyst Lead Handoff Artifacts` (`...GANGZ`) & `ERP` (`...SUSNAN`) | `STO_Optimization_Executive_Deck_v2.pptx`, `Supply Chain Morning Operations Roadmap.pptx`, `SCD_CentralOperations.pptx`, `2.2.2026_Supply Chain 2026 Strategic Portfolio Kick-off.pptx`* |
| 3 | `sites/hds-cto-pcoeh` | `Shared Documents` | `Analyst Lead Handoff Artifacts` (`...GANGZ`) | `Supply Chain SLA Performance and Bottlenecks.pdf`, `Supply Chain SLA Executive Summary.pdf` |
| 4 | `sites/hds-cto-pcoeh` | `Operational Standards/Roles and Responsibilities` | `ERP` (`...SUSNAN`) | `Product Roles Operating Model.pdf` |
| 5 | `sites/hds-cto-pcoeh` | `Quarterly Planning` | `ERP` (`...SUSNAN`) | `HD_Supply_Quarterly_Plan_to_Delivery_Role_Guide_v7 2.pdf` |
| 6 | `sites/hds-cto-pcoeh` | `_layouts/15/Doc.aspx` (Doc-ID Library) | `Analyst Lead Handoff Artifacts` (`...GANGZ`) | `Quarterly_Planning_Input_Supply Chain-IPR.xlsx`, `Quarterly_Planning_Input_ED_Supply_Chain+.xlsx`, `Quarterly_Planning_Plan_Readout_ED Supply Chain + Others.xlsx`, `Q4_2026_Planning_Readout_Commitments_and_Dependencies.pptx`, `Q1_2027_Planning_Readout_Commitments_and_Dependencies.pptx` |
| 7 | `teams/hds-cto-pte` | `Shared Documents/Commercial Channel/Sales Readiness/04. Weekly Transition Prep Calls/Wave 5 Calls` | `Analyst Lead Handoff Artifacts` (`...GANGZ`) & `ERP` (`...SUSNAN`) | `05. Wave 5 Supply Chain & Fullfillment.pdf`* |
| 8 | `teams/hds-sales-seps` | `_layouts/15/Doc.aspx` (Doc-ID Library) | `Analyst Lead Handoff Artifacts` (`...GANGZ`) | `Supply Chain - Art Hernandez.pptx` |
| 9 | `hdsupplyinc-my/personal/nicole_wilson_hdsupply_com` | `_layouts/15/Doc.aspx` (Personal OneDrive) | `Analyst Lead Handoff Artifacts` (`...GANGZ`) | `Supply Chain HR Org Charts_December2026.pptx` |
| 10 | `teams/hds-infosec-sapsec` | `_layouts/15/Doc.aspx` (Doc-ID Library) | `ERP` (`...SUSNAN`) | `Action Items of S4 Role Optimization.docx`, `Integrating SailPoint with SAP GRC.docx`, `TMS system integration with GRC.docx`, `Design document SCM.xlsx`, `SAP_Roles_Optimization_Project_Plan_ECC_S4_MDG_FIORI_EWM_Dated_2026-03-16_to_2026-07-31.xlsx` |

---

## Domain Expansion: `flex_logic_kitting` (James Miller Current-State SOP + Jeff McGraw Discovery Targets)

- **Domain:** `flex_logic_kitting` bridging `src_systems` (`sap`, `supplyworks`, `warehouse`, `customer_facing`) and `processes` (`order_entry`, `availability_check`, `flex_logic`, `consolidation`, `shipment_coordination`, `notification`) across **12 bounded contexts**, **25 entities**, and **14 OSQ / Return holons**.
- **Operational Sites & Systems:** `TX03`, `TX77 (verify whether TX07)`, `NJ22`, `GA02`; `SAP (Direct API + Bounded Signals)`, `SupplyWorks`, `HolonHubLive (:8900)`, `HubCore (:8000)`, `Stockopoly (:8181)`, `QUIPU`, `Rust RFID`, `M365 Teams`, `RPA`.
- **9-Step Current-State Kitting SOP (James Miller Slide):** Quote -> Floorplan Conversion -> Parent Qty Validation -> Build Order & `ATP+CO09+ZSTOCK` Availability -> Handle Backordered Kits -> Delivery Setup -> Save/Reopen Unit # -> Daily `ZSTOCK` Review (**Golden Rule:** *Do NOT change future kits solely because stock looks short today*; automated as `WAIT_FOR_SUPPLY_PRESERVE_KIT`) -> Outbound Print Validation.

---

## Release v2.4.0 (`HolonHubLive` & TX03/TX77 Kitting Physical Fulfillment Architecture)

- **Runtime Rename & `HubCore.zip` (`v1.0.22`):** Renamed legacy live runtime (`OsqLiveNetwork`) -> `HolonHubLive` (`Start-HolonHubLive.ps1`, `holonhub_live_temp.json`, `x_holonhub_live_v2`, `CON-HOLONHUB-LIVE-8900`).
- **TX03/TX77 Architectural Solutions:** Direct SAP API time-phased QOH (Snowflake `analytical-export-only`), Unified Physical Inventory Marketplace prohibiting virtual warehouses (`400`) + Weighted Greedy Dijkstra, tokenized split-location quotes, `2σ@10d`/`3σ@6d` expedite guardrails + 5-day CSR alerts + CTO scoring, IFR Auto-PO & Cancel-to-PO-Reduction Receiving Quarantine, Modular BOM flattening, Same-Day Duplicate STO `409` guard, in-app credit-hold RDD adjustment, `rust-rfid-open-tracker/v1` (`IS-*`/`CS-*` nodal SVG map), QUIPU note classification, Stockopoly bin coordinate bridge, and bounded SAP signals (`RAW_INVENTORY_ADJUST` blocked `403`).

---

## 5. Dual-Speed Cyber-Physical Nervous System (`v0.30.0` / `x_OSQ v2.5.0` / `x_DeepMap v1.3.0`)

- **Afferent Physical & Spatial Ingress:** `services/hubcore/annealing.py` (`quipuSource: "stockopoly"`, `IntakeForwarder.enqueue_distilled_telemetry()`), `services/hubcore/spatial.py` (`SpatialBridge.anchor_stockopoly_slot()` on `ENU_METER_WORLD_V1`), and `geospatial_relation.py` (`register_stockopoly_slot_anchor()`).
- **7th Chain (`Return`) & Hybrid Outbox Relay:** `return-quarantine-governance` registered in `hub_modules.json`; `services/hubcore/bus.py` (`outbox_relay_cursor.json`, `pull_from_owner()`, `relay_outbox_events()`) pulls `/api/v1/osq/outbox?sinceCursor=` and receives non-blocking `HUBCORE_RELAY_URL` pushes via `POST /api/v1/bus/relay`; analytical exports run via `export_watermarked_parquet()` / `POST /api/v1/dataplane/watermark`.
- **Pathway Bifurcation, M365 Escalation & Closed-Loop Reuptake:** `CyberPhysicalPathwayRouter` routes events across `REFLEXIVE_FAST_PATH`, `GOVERNED_OWNER_PATH`, `ANALYTICAL_EXPORT_PATH`, and `M365_ESCALATION_PATH` (`IMMEDIATE_CARD` `>= 0.85`, `SHIFT_DIGEST` `0.65..0.85`, `LOG_ONLY` `< 0.65`). Physical scans (`RECEIPT_SCAN`, `PICK_COMPLETE_KNOCKOFF`) auto-close open directives as `CLOSED_PHYSICAL_CONFIRMED` and fire `record_holon_reuptake_pulse()`.
