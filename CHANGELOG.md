# Changelog

## 0.4.0 - x_MRP holon (2026-12-15)

### Added
- `holons/x_mrp/` (v2.1.0): the x_MRP material requirements planning holon. Surfaces: the Hub module (`HolonHub_MRP.html`, `HolonHub_MRP_lite.html`) and the standalone `Case_Study_Workbench.html`. Includes `holon.json`, `SKILL.md`, `x_mrp.yaml`, `hub_module_mrp.json` (integrity hash matches the Hub build), `holon/x_mrp_quipu.py` (read-only `check` and `operator-steps`) and `docs/` (`QUIPU_INTEGRATION.md`, `INTEGRATION_REVIEW.md`).
- QUIPU mesh integration: x_MRP signs as its own source `x-mrp` (needs QUIPU 0.76.0 or later). Reads need no key; epochs and training records need an operator-minted key. A page keeps the key in memory only.
- `holons/registry.json`, `holons/hub/hub_modules.json` and `holons/README.md` list x_mrp (additions only).

## 0.3.1 - Marketplace writer key (2026-10-13)

### Changed
- Posts to the GARD-Shard Marketplace (tokenized WLS lots, GARD envelopes) carry StockOpolys writer key from GARD_MARKETPLACE_KEY in X-Marketplace-Key; the fleets marketplace refuses unkeyed writes.

## 0.3.0 — Photogrammetric connection (2026-10-11)

### Added
- `stockopoly.metrology`: local standards (personal; applied only with `photographed_owner` equal to the owner), published references and the EXIF focus prior ground photo scales through the existing WLS solver; every source is logged in `metrology_observations` under the photo's `sha256:` key. `metrology_obs_public` (no owner/basis, no personal pixel spans) mirrors to the shared Supabase `metrology_observations`. `export_error_stats` writes the unit-free statistics Perceptopoly reads.
- CLI `python -m stockopoly metrology import-standards | apply-standard | exif | report | export-stats`; API `/api/metrology/*` (403 for someone else's standard).
- EXIF reader takes SubjectDistance (`focus_distance_m`). Setting `metrology_exif_prior` (default off) feeds that prior to the solver.

### Fixed
- WLS bridge posted warehouse metrology to QUIPU as `perceptopoly` (game region); it now posts as `stockopoly` (operations) and no longer sends placeholder `standoff_m`/`range_m` of 1.0.
