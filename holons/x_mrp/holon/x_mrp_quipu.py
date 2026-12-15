#!/usr/bin/env python3
"""x_MRP <-> QUIPU: check a QUIPU for x_MRP, and print the operator's setup. Stdlib only.

  python holon/x_mrp_quipu.py check --quipu https://quipu.example --origin https://hub.example [--key-env QUIPU_EDGE_KEY_X_MRP]
  python holon/x_mrp_quipu.py operator-steps --origin https://hub.example

`check` only reads. It confirms QUIPU answers, is 0.76.0 or later, knows the x-mrp source, serves the epoch
state endpoint and the located reader, and allows the page's origin (and, if asked, a page opened from a
file). With --key-env it also sends one signed request that QUIPU refuses on purpose after checking the signature, to prove the key matches.

`operator-steps` prints what the operator does on the QUIPU host. Minting the key and adding x-mrp to the
edge grant are the operator's acts (Invariance #7): this script never writes a key, a grant or a setting.
"""
from __future__ import annotations

import argparse
import hashlib
import hmac
import json
import os
import sys
import time
import urllib.error
import urllib.request

SOURCE = "x-mrp"
MIN_VERSION = (0, 76, 0)
SIM = "x-mrp"


def _req(method, url, body=None, headers=None, timeout=8.0):
    data = None if body is None else json.dumps(body, separators=(",", ":")).encode()
    h = {"Accept": "application/json", "User-Agent": "x-mrp-quipu-check/1"}
    if data is not None:
        h["Content-Type"] = "application/json"
    h.update(headers or {})
    r = urllib.request.Request(url, data=data, method=method, headers=h)
    try:
        with urllib.request.urlopen(r, timeout=timeout) as resp:
            return resp.status, dict(resp.headers), resp.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, dict(e.headers), e.read().decode("utf-8", "replace")
    except (urllib.error.URLError, OSError) as e:
        return 0, {}, str(getattr(e, "reason", e))


def _ver(v):
    try:
        return tuple(int(x) for x in str(v).split(".")[:3])
    except ValueError:
        return (0, 0, 0)


def check(a) -> int:
    base, rows, bad = a.quipu.rstrip("/"), [], 0

    def row(name, ok, detail=""):
        nonlocal bad
        bad += 0 if ok else 1
        rows.append(("ok  " if ok else "FAIL") + "  " + name + ("  - " + detail if detail else ""))

    code, _, txt = _req("GET", base + "/health")
    row("QUIPU answers /health", code == 200, "HTTP %s" % code if code else txt[:120])
    if code != 200:
        print("\n".join(rows)); return 1
    hl = json.loads(txt or "{}")
    v = hl.get("version") or ""
    row("version %s >= %s" % (v or "?", ".".join(map(str, MIN_VERSION))), _ver(v) >= MIN_VERSION)
    code, _, txt = _req("GET", base + "/guidance?source=" + SOURCE)
    row("knows source x-mrp (guidance)", code == 200, "HTTP %s" % code)
    code, _, txt = _req("GET", base + "/api/v1/deepmap/epochs/state?sim=" + SIM)
    st = json.loads(txt) if code == 200 else {}
    row("epoch state endpoint", code == 200 and "next_attempt" in st, "epoch %s" % st.get("epoch") if st else "HTTP %s" % code)
    code, _, txt = _req("POST", base + "/slm", {"kind": "classify", "located": SIM, "prompt": "probe", "labels": ["yes", "no"]})
    res = (json.loads(txt).get("result") or {}) if code == 200 else {}
    row("located reader answers", res.get("model") == "mesh-slm/located-nonlinear", res.get("model") or "HTTP %s" % code)
    for origin in a.origin:
        code, hd, _ = _req("GET", base + "/api/v1/deepmap/epochs/state?sim=" + SIM, headers={"Origin": origin})
        acao = {k.lower(): v for k, v in hd.items()}.get("access-control-allow-origin")
        row("CORS read allowed for %s" % origin, acao == origin, "Access-Control-Allow-Origin: %s" % acao)
        code, hd, _ = _req("OPTIONS", base + "/epoch/verify", headers={"Origin": origin, "Access-Control-Request-Method": "POST",
                                                                         "Access-Control-Request-Headers": "content-type,x-quipu-signature"})
        acao = {k.lower(): v for k, v in hd.items()}.get("access-control-allow-origin")
        row("CORS signed writes allowed for %s" % origin, acao == origin, "needed only to run epochs or send training from that page")
    if a.file:
        code, hd, _ = _req("GET", base + "/api/v1/deepmap/epochs/state?sim=" + SIM, headers={"Origin": "null"})
        acao = {k.lower(): v for k, v in hd.items()}.get("access-control-allow-origin")
        row("a page opened from a file can read (QUIPU_CORS_ALLOW_FILE=1)", acao == "null", "Access-Control-Allow-Origin: %s" % acao)
    if a.key_env:
        key = os.environ.get(a.key_env, "")
        if not key:
            row("edge key in $%s" % a.key_env, False, "not set")
        else:
            # Signed, but with an empty simulation name: QUIPU checks the signature first (wrong key: 401)
            # and then refuses the body (400). A 400 proves the key and changes nothing.
            body = json.dumps({"sim": "", "source": SOURCE}, separators=(",", ":")).encode()
            path, ts = "/epoch/verify", str(int(time.time()))
            idem = hashlib.sha256(b"x-mrp-key-probe" + ts.encode()).hexdigest()[:40]
            msg = "POST\n" + path + "\n" + ts + "\n" + hashlib.sha256(body).hexdigest() + "\n" + idem
            sig = hmac.new(bytes.fromhex(key), msg.encode(), hashlib.sha256).hexdigest()
            r = urllib.request.Request(base + path, data=body, method="POST", headers={
                "Content-Type": "application/json", "X-Quipu-Source": SOURCE, "X-Quipu-Timestamp": ts,
                "X-Quipu-Signature": sig, "X-Quipu-Idempotency": idem})
            try:
                urllib.request.urlopen(r, timeout=8); code = 200
            except urllib.error.HTTPError as e:
                code = e.code
            except (urllib.error.URLError, OSError):
                code = 0
            row("edge key for x-mrp accepted", code == 400, "HTTP %s (400 = signature accepted, body refused on purpose; 401 = wrong key)" % code)
    print("\n".join(rows))
    return 1 if bad else 0


def operator_steps(a) -> int:
    origins = a.origin or ["<the origin the Hub page is served from>"]
    print("""# On the QUIPU host (operator). x_MRP cannot do these itself.

1. Deploy QUIPU 0.76.0 or later (x-mrp source profile, located reader, epochs, epoch state endpoint).

2. Mint the x-mrp edge key (adds it to the keys file; existing keys are kept):
     python -m src.quipu.qpsi.edge_admission mint x-mrp
   Give the printed QUIPU_EDGE_KEY_X_MRP value to the people who run epochs; it is typed into the Mesh tab.

3. Add x-mrp to the edge grant ($QUIPU_EDGE_GRANT_FILE), next to the other sources:
""")
    print(json.dumps({"x-mrp": {"max_tokens_per_hour": 10000, "browser_origins": origins}}, indent=2))
    print("""
4. Allow the page to reach QUIPU from a browser:
     QUIPU_CORS_ORIGINS=<existing>,%s
     QUIPU_CORS_ALLOW_FILE=1      # copies opened from disk may read (writes still need null in QUIPU_CORS_ORIGINS)

5. Restart QUIPU, then check from any machine:
     python holon/x_mrp_quipu.py check --quipu <QUIPU URL> --origin %s --file --key-env QUIPU_EDGE_KEY_X_MRP
""" % (",".join(origins), " --origin ".join(origins)))
    return 0


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("check", help="read-only checks of a QUIPU for x_MRP")
    c.add_argument("--quipu", required=True)
    c.add_argument("--origin", action="append", default=[], help="page origin to check CORS for (repeatable)")
    c.add_argument("--file", action="store_true", help="also check reads from a page opened from a file")
    c.add_argument("--key-env", help="env var holding the x-mrp edge key, to check it is accepted")
    o = sub.add_parser("operator-steps", help="print the operator's setup for x_MRP")
    o.add_argument("--origin", action="append", default=[])
    a = ap.parse_args(argv)
    return check(a) if a.cmd == "check" else operator_steps(a)


if __name__ == "__main__":
    sys.exit(main())
