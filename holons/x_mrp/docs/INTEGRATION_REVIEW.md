# x_MRP v2.0.0 — Hub integration review and install notes

## Sources reviewed

- `loadopoly/Antigravity`: the partial clone on this computer (commit 150deff). The GitHub connection used here has no access to that repository.
- Embedded Kernel (`HubHolon/Embedded_Kernel`): `catalog.json`, `web/bridge.js`, `web/app.js`, `config/interaction-topology.json`, `interactions.py`, `server.py`, and the originals `MRP-76a6deab.html` (x_MRP v1.2) and `OSQ-90ebaf21.html`.
- `x_APP_RECREATION/holons/x_mrp.yaml` (v1.2.0) and `x_osq.yaml`.

## How x_OSQ and x_SLOT interact today

1. The Hub has two message planes, and they were not connected:
   - The Holon Core file bus: `hub_bus.json` in the shared workspace folder. MRP v1.2, OSQ v3.1, PFEP and BOM use it. Inside the Embedded Kernel, `bridge.js` supplies the folder as a virtual directory.
   - The HolonHubLive mesh: the browser channel `x_holonhub_live_v2`. x_OSQ v2.x and x_SLOT use it.
2. x_SLOT posts `holon-event` messages (`stockopoly.slot.shortage_flagged`, `pick_confirmed`, `relocated`, `dc_assigned`, `spatial_verified`, `shadow_reconciled`, `shuttle_dispatched`). No page consumed them.
3. x_OSQ posts only `ui-hint` messages and listens only for `ui-hint`.
4. The two use different envelopes. x_SLOT uses `from`, `type: 'holon-event'` and `eventType`. x_OSQ uses `sender`, `type: 'ui-hint'` and `kind`.
5. x_SLOT calls fixed localhost endpoints (HubCore `:8000 /api/v1/spatial/stockopoly-slot`, holonHubApi `:8900`) and carries a fixed team roster. x_OSQ calls `/api/v1/osq/stockopoly/slot-lookup` with demo values.
6. A browser channel reaches only pages from the same origin. The mesh works only when the holons are served from one origin.
7. HolonCore 1.1.0 `saveOwnData` posts its bus message without waiting for it. A second message posted right after can overwrite the first, because each post reads and rewrites the whole `hub_bus.json`. The x_MRP test found this: `plan.released` was lost when `shortage.detected` followed it. x_MRP now saves with `announce: false` and posts its messages one after another. Other holons that post straight after `saveOwnData` can lose messages in the same way.

## What x_MRP v2.0.0 does in the Hub

| Plane | Direction | Message or file | What happens |
|---|---|---|---|
| File bus | in | `bom.updated`, `safetystock.updated`, `partmaster.updated`, `catalog.updated` | Reloads the indexes and recalculates Workbench and Order rhythm |
| File bus | out | `presence.online` | When the workspace folder is connected |
| File bus | out | `plan.released` | On Publish plan (`plannedOrders`, `moqSavings`, `source`, `scenario`, `version`) |
| File bus | out | `shortage.detected` | On Publish plan when lines are short; and for x_SLOT pick shortages when the bridge is on (one message per item per minute, tagged `bridgedBy: x_mrp`) |
| Files | out | `mrp_data.json`, `hub_index_mrp.json`, `holon_workspace.json`, `_backups/` | v1.2 data shape plus `planSource`, `twin` and `twinInputs`; part index `part -> { net, planQty, release, supplier }` |
| Files | in | `hub_index_bom.json`, `hub_index_safetyStock.json`, `hub_part_master.json` | Live BOM, x_OSQ safety stock, part master |
| Mesh | in | x_SLOT `holon-event` | `shortage_flagged` flags the item in Materials and the inspector; every event appears in the live feed |
| Mesh | in | x_OSQ `ui-hint` | Appears in the live feed |
| Mesh | out | `mrp.plan.released`, `mrp.shortage.detected`, `mrp.presence.online` | x_SLOT envelope with `holonId: x_mrp`, `module: x_MRP`, `axis: time`, `capability: mrp.readiness-twin` |
| HTTP | in | `GET /api/v1/osq/inventory/time-phased` | Loaded as a data source: stock at T+0 (reservations and excluded storage held back), in-transit transfers at their ETA |
| HTTP | out | `POST /api/v1/osq/stockopoly/slot-lookup` | Slot lookup for the selected item |

Messages from other holons are data. They are shown and can flag items; they never change a plan or a scenario. Actions for QUIPU are only staged for a person to authorise.

### Publishing

- Plan source "Hub workspace data": `mrp_data.json` is written in the v1.2 shape, as before.
- Plan source "This workspace": the Hub's own items, BOM, demand and open supply in `mrp_data.json` stay as they are. The workspace's inputs are added as `twinInputs`, and `run`, `moq` and `hub_index_mrp.json` carry the workspace plan. `planSource` says which.
- Without a connected folder, Publish plan downloads `mrp_data.json` and `hub_index_mrp.json`.

## What is kept from x_MRP v1.2

- `appId: mrp`, `mrp_data.json`, schema version 1, and the HOLON-CORE 1.1.0 block byte for byte (sha256 `7f61e7be…`), so the Integrator can still upgrade it in place.
- The planning engine: low-level codes, BOM explosion, net = gross + safety stock − (on hand + scheduled), safety stock from the x_OSQ index, then the part master, then the item; lot sizing LFL, EOQ or min/max raised to the MOQ; release = earliest due − lead time; exceptions for past-due releases and seed safety stock; the same KPIs.
- The MOQ order rhythm: demand scenarios (sales ×0.9, forecast ×1.05, safety stock ×1.2, blend ×1), ship day, horizon, supplier packages, pooled MOQ and the discount tiers.
- The live BOM from `hub_index_bom.json` with effectivity, stub items for new parts, and demo demand for the top item.
- `getStats` (`parts`, `planned`, `moqSavings`) and the part index shape.
- The v1.2 tabs map to: Workbench and Exceptions → Workbench; MOQ → Order rhythm; Live → Holon Hub; Guide → Help. The v1.2 Pipeline tab has no separate view; the calculation steps are described at the top of Workbench.
- One addition: an exception when a min/max order is capped at the max below the net requirement. v1.2 capped it without a message.

## Accessibility

Target: WCAG 2.2 level AA.

- Landmarks (banner, navigation, main, two side panels, footer), a skip link, one level-1 heading, a heading for every view and section.
- Every control has a programmatic name. Results and changes are announced in a polite status region; errors in an alert region.
- Themes: system, dark, light and high contrast. Windows contrast themes (forced colours) are supported. Text contrast is at least 4.5:1; control borders and focus rings at least 3:1.
- Status uses an icon and a word, never colour alone. Charts have a text summary, keyboard reading (arrow keys) and a data table. The schedule chart has a table view.
- Keyboard: tables with clickable rows are one Tab stop with arrow keys and Enter; the schedule chart has arrow keys, Enter to open a run, and S then Enter to swap two runs (the keyboard alternative to dragging); focus returns to the same control after each update, and moves to the view heading after a view change.
- Reduced motion is respected. At narrow widths and at 200% zoom the layout is one column and the side panels collapse. Controls are at least 24 by 24 pixels, or spaced as WCAG 2.5.8 allows.
- Known limits: the tooltip that follows the mouse is not read by screen readers (its content is in keyboard reading and the data tables). PDF intake needs a text layer.

## Install

1. Embedded Kernel: copy `HolonHub_MRP_lite.html` into `Embedded_Kernel/originals/` under the name given in `catalog_entry_mrp.json` (`source`). Replace the `mrp` entry in `catalog.json` with that entry and restart the kernel. Keep `MRP-76a6deab.html` until the new page has been checked.
2. Hub_v10: register `hub_module_mrp.json` (moduleId `x_mrp`, entrypoint `HolonHub_MRP.html`).
3. x_APP_RECREATION: compare `x_mrp.yaml` (2.0.0) with `holons/x_mrp.yaml` (1.2.0) before replacing it. The `compat` block maps the old event names.
4. Mesh: serve the page from the same origin as x_SLOT and x_OSQ (for example from the HolonHubLive static folder), or the browser channel will not reach it.
5. HTTP: the HolonHubLive engine must allow the page's origin (CORS) for time-phased inventory and slot lookup.

The full build (`HolonHub_MRP.html`) opens a sample workspace with masked customer names. The lite build opens an empty workspace; with no Hub folder connected, Workbench and Order rhythm show the v1.2 demo data.

## Tests run

- Engine regression: 0 mismatches against v1 on 5,440 requirement lines (baseline and a swap scenario); model round trip identical; pipeline revenue unchanged.
- End to end (Chromium): 21 checks on workspaces, file mapping, connectors with secret headers, masking, scenarios, gates, spoken notes and persistence; 19 checks on the Hub with a simulated workspace folder, bus messages, an x_SLOT page posting on the mesh, simulated HolonHubLive endpoints, publishing with and without a folder, the keyboard swap and table rows.
- Accessibility: axe-core 4.14 with the WCAG 2.0, 2.1 and 2.2 A and AA rules on 16 views and 7 Policy tabs in the dark, light and high-contrast themes, the mapping editor, and 4 views at 320 px wide: 74 states, no violations. Best-practice rules on 9 views: none. Keyboard and preference checks: 10 of 10.
- Not tested: real screen readers (NVDA, JAWS, VoiceOver), the Embedded Kernel bridge itself, a running HolonHubLive engine and live x_SLOT and x_OSQ pages (these were simulated).
