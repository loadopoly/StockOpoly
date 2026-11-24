#!/usr/bin/env python3
"""Merge connector JSON inventories without inventing values."""
import argparse, json

KEYS = ["name", "workload", "environmentId", "clientId", "applicationObjectId",
        "servicePrincipalId", "oauthReferenceId", "mcpRegistrationId", "mcpUrl",
        "authenticationType", "delegatedGrants", "applicationGrants", "consentState",
        "health", "testedAt"]
PLACEHOLDERS = ("<YOUR_", "${", "YOUR_DEV_TUNNEL")

def records(data):
    if isinstance(data, list): return data
    for key in ("items", "value", "results"):
        if isinstance(data.get(key), list): return data[key]
    return [data]

def ident(r):
    return str(r.get("mcpRegistrationId") or r.get("clientId") or r.get("servicePrincipalId") or r.get("name") or "unknown")

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("inputs", nargs="+")
    ap.add_argument("-o", "--output")
    a = ap.parse_args()
    merged = {}
    for path in a.inputs:
        with open(path, encoding="utf-8") as f: data = json.load(f)
        for row in records(data):
            k = ident(row)
            target = merged.setdefault(k, {x: None for x in KEYS} | {"evidence": [], "conflicts": {}})
            for field in KEYS:
                val = row.get(field)
                if val in (None, "", []): continue
                if isinstance(val, str) and any(p in val for p in PLACEHOLDERS):
                    target.setdefault("placeholders", {})[field] = val
                    continue
                if target[field] in (None, "", []): target[field] = val
                elif target[field] != val:
                    target["conflicts"].setdefault(field, [target[field]])
                    if val not in target["conflicts"][field]: target["conflicts"][field].append(val)
            target["evidence"].append({"source": path, "sourceReference": row.get("sourceReference")})
    output = {"items": list(merged.values())}
    text = json.dumps(output, indent=2)
    if a.output:
        with open(a.output, "w", encoding="utf-8") as f: f.write(text + "\n")
    else: print(text)

if __name__ == "__main__": main()
