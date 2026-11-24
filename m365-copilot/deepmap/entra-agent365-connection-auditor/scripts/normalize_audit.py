#!/usr/bin/env python3
"""Normalize heterogeneous audit JSON into a stable connection inventory.
Input may be a list or an object containing `items`. No network access is used.
"""
import argparse, json, sys

FIELDS = [
    "name", "workload", "clientId", "applicationObjectId", "servicePrincipalId",
    "environmentId", "oauthReferenceId", "mcpRegistrationId", "mcpUrl",
    "authenticationType", "delegatedGrants", "applicationGrants", "health",
    "evidence", "status"
]

def first(obj, *keys):
    for key in keys:
        if key in obj and obj[key] not in (None, ""):
            return obj[key]
    return None

def normalize(item):
    out = {k: None for k in FIELDS}
    aliases = {
        "name": ("name", "displayName"), "workload": ("workload", "type"),
        "clientId": ("clientId", "appId"), "applicationObjectId": ("applicationObjectId", "applicationId"),
        "servicePrincipalId": ("servicePrincipalId", "spId"), "environmentId": ("environmentId", "envId"),
        "oauthReferenceId": ("oauthReferenceId", "connectionReferenceId", "referenceId"),
        "mcpRegistrationId": ("mcpRegistrationId", "registrationId"), "mcpUrl": ("mcpUrl", "url"),
        "authenticationType": ("authenticationType", "authType"), "delegatedGrants": ("delegatedGrants", "oauth2PermissionGrants"),
        "applicationGrants": ("applicationGrants", "appRoleAssignments"), "health": ("health", "connectionHealth"),
        "evidence": ("evidence", "source"), "status": ("status",)
    }
    for target, keys in aliases.items(): out[target] = first(item, *keys)
    placeholder_values = [v for v in out.values() if isinstance(v, str) and ("<YOUR_" in v or "${" in v)]
    if placeholder_values: out["status"] = "placeholder"
    elif not out["status"]: out["status"] = "configured-not-verified" if out["mcpUrl"] or out["name"] else "missing"
    return out

def main():
    p = argparse.ArgumentParser()
    p.add_argument("input")
    p.add_argument("-o", "--output")
    a = p.parse_args()
    with open(a.input, encoding="utf-8") as f: data = json.load(f)
    items = data.get("items", data) if isinstance(data, dict) else data
    if not isinstance(items, list): raise SystemExit("input must be a list or an object containing items")
    result = {"items": [normalize(x) for x in items]}
    text = json.dumps(result, indent=2)
    if a.output:
        with open(a.output, "w", encoding="utf-8") as f: f.write(text + "\n")
    else: print(text)

if __name__ == "__main__": main()
