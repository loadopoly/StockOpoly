---
name: x-mrp
description: x_MRP holon for Holon Hub. Material requirements planning on Hub data, a readiness twin for production schedules (reservations, scenarios, approval gates, time potentials, excess and expiry), pipeline demand with constrained and unconstrained revenue, governed actions staged on QUIPU, and a QUIPU mesh link (Nonlinear Located SLM answers, simulation epochs, training records, live or offline snapshot). Single-file HTML; multi-organisation workspaces.
---
# x_MRP — material planning, readiness twin, pipeline and QUIPU mesh

x_MRP (v2.1.0, manifest [holon.json](holon.json), descriptor [x_mrp.yaml](x_mrp.yaml)) is the Holon Hub's planning holon.
It runs entirely in the browser: one HTML file, IndexedDB workspaces, no server needed. Each workspace is one
organisation, site or project with its own data, mappings, policy and approval gates.

## Surfaces

| File | Use |
|---|---|
| `HolonHub_MRP.html` | Hub module with the sample workspace |
| `HolonHub_MRP_lite.html` | Same code without the sample (Embedded Kernel) |
| `Case_Study_Workbench.html` | Interview edition: the two case studies, CS_1 and CS_2 seed-9 baselines, DEFAULT raw runs with an SCB Insight after each run |

## What it does

| Area | Views | Notes |
|---|---|---|
| Net requirements | Materials, Workbench, Order rhythm | Gross to net with safety stock and BOM explosion; LFL / EOQ / MINMAX raised to MOQ; supplier MOQ pooling |
| Readiness twin | Schedule, Readiness, Compare, EOE | Reservations first come, first served by need date: stock first-expiry-first-out, open POs at promise + release, then a pull-in or a planned order; scenarios and approval gates |
| Pipeline | Pipeline, Intake | Opportunities with constrained (slot) and unconstrained monthly revenue, award probability, suites; rule-based extraction from proposals |
| Governance | Twin loop | Stages `process_studio.propose/1` on QUIPU. Never authorises or executes |
| QUIPU mesh | Mesh (QUIPU) | Live or offline; located-reader answers; epochs; opt-in training records |

## QUIPU

x_MRP talks to QUIPU as its own source, **`x-mrp`** (QUIPU 0.76.0 or later: profile `material_planning`, brain axis,
sibling `supply-chain-brain`). Setup, what is sent and the operator's steps: [docs/QUIPU_INTEGRATION.md](docs/QUIPU_INTEGRATION.md).

- **Connects on open** to the address saved in the browser, carried in the file, or given as `?quipu=` in the page
  address. The top-bar badge says `QUIPU live` or `QUIPU offline · snapshot <date>`.
- **Offline** (unreachable, blocked by the network or by CORS, or down): the page runs on the last snapshot and
  retries every minute. "Save a copy of this workbook with this snapshot" writes a standalone copy carrying the
  address and the snapshot, never the edge key.
- **Located reader.** Discovery settings are asked of QUIPU's Nonlinear Located SLM; each answer shows its
  confidence, and under the threshold the stated answer is used. A person presses Apply.
- **Epochs.** "Run an epoch" has QUIPU judge the reader against the stated answers, train, and advance the epoch
  when enough pass (myelin gate). Signed with the x-mrp key, typed per session. For unattended epochs through
  HubCore, use x-deepmap-ops (Perceptopoly `holons/x_deepmap/ops`).
- **Training records**, only with the send switch on: imports, Monte Carlo runs, search results and applied
  settings as counts, settings, seed and costs. Never rows, names or file contents.

Check a QUIPU for x_MRP (read-only): `python holon/x_mrp_quipu.py check --quipu <URL> --origin <page origin> --file`.

## Governance

x_MRP cannot mint its key, add itself to QUIPU's edge grant or widen an origin; those are the operator's acts
(Invariance #7). Mesh answers are proposals a person applies; twin-loop actions are staged only; the workbench's
CS_1 and CS_2 baselines change only when someone presses Apply.
