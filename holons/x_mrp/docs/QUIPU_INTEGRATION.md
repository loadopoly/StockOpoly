# x_MRP and QUIPU

x_MRP reaches QUIPU from the browser as source **`x-mrp`**. Reads are unsigned. Writes are HMAC-signed with the
x-mrp edge key, which a person types into the Mesh tab for the session; the page never stores, embeds or
exports it.

Requires QUIPU **0.76.0** or later (x-mrp source profile, Nonlinear Located SLM, simulation epochs, epoch state
endpoint, file-origin reads).

## What x_MRP calls

| Call | Signed | Purpose |
|---|---|---|
| `GET /health` | no | reachability and version |
| `GET /api/v1/deepmap/epochs/state?sim=` | no | epoch ledger, open attempt, committed attempts, the reader's anchor (single source of truth) |
| `GET /guidance?source=x-mrp`, `GET /deepmap`, `GET /relational` | no | drawn in the Mesh tab; kept in the snapshot |
| `POST /epoch/propose` | no | the located reader's answers to the open settings (reads only) |
| `POST /slm` with `located` | no | classify through the located reader |
| `POST /epoch/verify` | yes | one epoch: judge against the stated answers, commit atomically, train, maybe advance |
| `POST /observe`, `POST /feedback` | yes | derived training records, only with the send switch on |
| `POST /api/process_studio/propose` | yes | governed actions from the Twin loop, staged only |

Simulations: `x-mrp` for the Hub module, `case-mrp` for the Case Study Workbench.

## What leaves the page

Only with the send switch on, and only derived figures: counts of lines, lots and POs; settings; seed; costs and
verdicts. Never rows, client or item names, part numbers or file contents.

## Operator setup (on the QUIPU host)

`python holon/x_mrp_quipu.py operator-steps --origin <page origin>` prints these with your values.

1. Deploy QUIPU 0.76.0 or later.
2. Mint the key: `python -m src.quipu.qpsi.edge_admission mint x-mrp`. Hand the printed value to the people who
   run epochs.
3. Add `x-mrp` to the edge grant (`QUIPU_EDGE_GRANT_FILE`) with a token ceiling and the page's origin in
   `browser_origins`.
4. Allow the page's origin: add it to `QUIPU_CORS_ORIGINS`. For copies opened from disk (`Origin: null`), set
   `QUIPU_CORS_ALLOW_FILE=1`: such a page may read; writes from it still need `null` listed in
   `QUIPU_CORS_ORIGINS`.
5. Restart QUIPU and check: `python holon/x_mrp_quipu.py check --quipu <URL> --origin <origin> --file --key-env QUIPU_EDGE_KEY_X_MRP`.

x_MRP cannot do steps 2 to 4 itself (Invariance #7): the holon asks, the operator grants.

## Building with an address

`QUIPU_URL=https://quipu.example node build.js` (and `build_interview.js`) carries the address in the file, so it
connects on any computer without setup. `out/mesh_snapshot_hub.json` (Hub) or `out/mesh_snapshot.json`
(workbench), when present, is the snapshot the page starts from offline. A live session can also save a copy of
the page with its current snapshot.

## Crash safety of epochs

Each epoch attempt has an id and runs in two atomic writes on QUIPU: the judgment is journaled, then one SQLite
transaction writes the training text, the moved anchor and the ledger. A worker or QUIPU killed at any point
loses nothing and applies nothing twice; a retried attempt resumes or replays. x-deepmap-ops reconciles HubCore's
tasks from the same state endpoint.
