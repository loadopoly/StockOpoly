---
name: x-osq
description: x_OSQ Holon - Order, Sales, Quote & Intelligent Forecast Governance Holon for Holon Hub. Ingests CPQ / Salesforce / SAP quote feeds, applies accepted-quote eligibility and 6-month horizon gating, retires Snowflake transformation logic (proration, deltas, deduplication), engages QUIPU as an intelligent participant worker for 70%+ over-forecast suppression, confidence scoring, SKU replacement handling without duplicate demand, and lead-time simulation, enforces the Emergency Brake exception gate, transforms demand into 26 weekly Blue Yonder replenishment buckets with front-loading recommendations, and orchestrates Blue Yonder and SAP reservation connectors.
---
# x_OSQ — Order, Sales, Quote & Intelligent Forecast Governance Holon

## 1. Architectural Role in Holon Hub
`x_osq` (v1.0.0, manifest [holon.json](holon.json)) is a sovereign domain Holon in the Holon Hub architecture. It implements the **Hybrid+ intelligent orchestration model**:

> **Core Architectural Principle:** QUIPU is a participant intelligence Holon inside Holon Hub, not the control plane. HubCore owns routing, governance, events, connectors, and observability. Blue Yonder remains the dedicated replenishment and planning engine. Snowflake is retired as a business rules engine and retained solely as a persistence and analytics layer.

```text
CPQ / Salesforce / SAP
          │
          ▼
   Stage 1: Intake Normalizer (Accepted-quote eligibility, 26-week horizon)
          │
          ▼
   Stage 2: Forecast Cleanser (Current-month proration, deltas, deduplication - Retires Snowflake)
          │
          ▼
   Stage 3: QUIPU Intelligence Worker
     - Confidence scoring (EMA calibration)
     - 70%+ over-forecast suppression
     - SKU replacement handling (no duplicate demand)
     - Import vs domestic lead-time simulation
     - Front-loading optimization
          │
          ▼
   Stage 4: Forecast Governance Gate (Emergency Brake, approval workflows, audit)
          │
          ▼
   Stage 5: Blue Yonder Transformation Worker (26-week replenishment buckets, front-loading)
          │
          ▼
   Stage 6: Integration Connectors (Blue Yonder export & SAP material reservation sync)
```

---

## 2. Constraints Handled by x_OSQ & QUIPU

| Operational Constraint | Legacy Flow (Snowflake) | x_OSQ + QUIPU Holon Flow |
|---|---|---|
| **70%+ Over-Forecasting** | Inflated numbers passed directly to BY, causing premature safety stock buildup. | QUIPU detects inflation ratio > 1.70, penalizes confidence, and suppresses excess forecast to historical pace ceiling. |
| **SKU Replacement** | Manual spreadsheet mapping or duplicate demand published for both old and new SKUs. | QUIPU smoothly transitions demand to replacement SKU at effective cutoff week and zeros legacy SKU demand, preventing double-counting. |
| **Emergency Brake** | Manual intervention after orders placed or inventory arrives at DC. | Automated Governance Gate trips on volume spikes or low confidence (<0.25), placing batch in `HELD` state for planner sign-off. |
| **Front-Loading Risk** | Blanket front-loading creates immediate inventory holding costs and cash drain. | QUIPU evaluates inventory risk and confidence; authorizes front-loading only for stable domestic lines while blocking risky import traps. |
| **Import vs Domestic Variability** | Single lead-time assumption across domestic and overseas procurement. | QUIPU simulates lead-time sensitivity, flagging 16+ week import lines consuming high percentages of the 26-week planning horizon. |
| **Snowflake Transformation Logic** | Brittle SQL scripts handling proration, deltas, and business rules in the warehouse. | Fully migrated into sovereign, reproducible, testable Holon stages (`normalize`, `cleanse`, `transform`). |
| **Blue Yonder Cadence** | Ad-hoc extracts without strict planning buckets. | Canonical weekly buckets (W01-W26) tailored specifically for Blue Yonder's 6-month replenishment cycle & First-Monday front-loading. |
| **SAP Reservations** | Manual alignment between supply chain plan and ERP material reservations. | Automated synchronization payload generates SAP reservation items (Movement 261) for near-term accepted project demand. |
| **DC Kitting & FlexLogic (`flex_logic_kitting`)** | 9-step manual DC kitting (`TX03`, `TX77`/`TX07`, `NJ22`, `GA02`); paper `CO09` past-due PO traps & daily `ZSTOCK` shortages triggering destructive edits to future kits. | Two-stage kitting check (`Var1=10d`/`Var2=6d`), tri-source availability (`ATP+CO09+ZSTOCK`), Slide Step 8 Golden Rule (`WAIT_FOR_SUPPLY_PRESERVE_KIT`), 9-step workflow (`kitting.workflow.execute`), `LinehaulMatchUp475`, and `DeepMap` 11-holon event routing (`RPAQueue`, `NotificationEvent`). |

---

## 3. Stages and Skills Inventory

| Stage # | Stage Skill | Function | Mode |
|---|---|---|---|
| 0 | [osq-forecast-unified-control-plane](osq-forecast-unified-control-plane/SKILL.md) | Control plane narrative and contract verification | orchestration |
| 1 | [osq-intake-normalizer](osq-intake-normalizer/SKILL.md) | Normalizes CPQ/Salesforce/SAP; filters accepted quotes; enforces 26-week horizon | read-only |
| 2 | [osq-forecast-cleanser](osq-forecast-cleanser/SKILL.md) | Proration, delta detection, duplicate prevention (retires Snowflake) | transformation |
| 3 | [osq-quipu-intelligence](osq-quipu-intelligence/SKILL.md) | QUIPU participant: confidence scoring, 70%+ suppression, substitutions, lead times | intelligence |
| 4 | [osq-governance-gate](osq-governance-gate/SKILL.md) | Emergency Brake exception evaluation and held-task workflows | governance-gate |
| 5 | [osq-by-transformation-worker](osq-by-transformation-worker/SKILL.md) | 26-week Blue Yonder replenishment bucket transformation and front-loading realization | transformation |
| 6 | [osq-by-sap-connector](osq-by-sap-connector/SKILL.md) | Blue Yonder publication payload and SAP reservation synchronization manifest | connector-sync |

---

## 4. Routing Guide

| User Intent | Stages Activated | Primary Output |
|---|---|---|
| "Ingest quotes and check accepted status" | 1 | `01_intake_normalized.json` |
| "Cleanse forecast and check deltas vs last week" | 1 → 2 | `02_forecast_cleansed.json` |
| "Run QUIPU forecast intelligence and over-forecast check" | 1 → 2 → 3 | `03_quipu_curated.json` |
| "Check Emergency Brake and exception status" | 1 → 2 → 3 → 4 | `04_governance_decision.json` |
| "Transform demand for Blue Yonder weekly buckets" | 1 → 2 → 3 → 4 → 5 | `05_blue_yonder_transformed.json` |
| "Generate Blue Yonder feed and SAP reservations" | 1 → 2 → 3 → 4 → 5 → 6 | `06_connector_sync_manifest.json` |
| "Execute full end-to-end forecast pipeline" | 0 through 6 | Complete publication package |

---

## 5. Holon Runner CLI Reference

The Holon runner (`holon/x_osq.py`) provides single-stage and complete pipeline execution:

```bash
# Run end-to-end forecast pipeline
python holon/x_osq.py run -i holon/samples/sample_cpq_quotes.json -p holon/samples/sample_previous_publication.json --mode adaptive

# Ingest and normalize raw quotes
python holon/x_osq.py intake -i holon/samples/sample_cpq_quotes.json

# Cleanse forecast and track deltas
python holon/x_osq.py cleanse -i out/01_intake_normalized.json -p holon/samples/sample_previous_publication.json

# Run QUIPU curation, 70%+ suppression, and SKU substitution
python holon/x_osq.py quipu -i out/02_forecast_cleansed.json

# Evaluate Emergency Brake
python holon/x_osq.py gate -i out/03_quipu_curated.json --mode adaptive

# Transform into Blue Yonder weekly buckets
python holon/x_osq.py transform -i out/04_governance_decision.json

# Generate Blue Yonder export & SAP reservations
python holon/x_osq.py sync -i out/05_blue_yonder_transformed.json --plant PLANT-1010
```
