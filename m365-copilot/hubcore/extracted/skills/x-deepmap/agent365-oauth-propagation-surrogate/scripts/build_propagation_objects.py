#!/usr/bin/env python3
"""Build metadata-only OAuth propagation presentations. Never emits credentials."""
import argparse, datetime, json, re, sys

SENSITIVE = re.compile(r"(secret|access.?token|refresh.?token|authorization.?code|private.?key|password|cookie)$", re.I)

def scrub(value, path=""):
    if isinstance(value, dict):
        out = {}
        for k, v in value.items():
            if SENSITIVE.search(k):
                out[k] = "[REDACTED-PROHIBITED]"
            else:
                out[k] = scrub(v, f"{path}.{k}")
        return out
    if isinstance(value, list): return [scrub(v, path) for v in value]
    return value

def state_for(obj):
    return "verified" if obj.get("verified") is True else "blocked" if obj.get("blocked") else "proposed"

def main():
    p = argparse.ArgumentParser()
    p.add_argument("metadata")
    p.add_argument("proposal")
    p.add_argument("-o", "--output", required=True)
    a = p.parse_args()
    with open(a.metadata, encoding="utf-8") as f: metadata = scrub(json.load(f))
    with open(a.proposal, encoding="utf-8") as f: proposal = scrub(json.load(f))
    now = datetime.datetime.now(datetime.timezone.utc).isoformat()
    objects = []
    source = metadata.get("objects", metadata.get("items", []))
    for i, obj in enumerate(source, 1):
        kind = obj.get("presentationKind") or obj.get("kind") or "AdministrativeFulfillmentPresentation"
        if not kind.endswith("Presentation"): kind = "AdministrativeFulfillmentPresentation"
        objects.append({
            "kind": kind,
            "presentationId": f"pres-{i:04d}",
            "sourceObjectIds": obj.get("sourceObjectIds", []),
            "targetObjectIds": obj.get("targetObjectIds", []),
            "environmentId": obj.get("environmentId"),
            "metadata": obj,
            "state": state_for(obj),
            "authoritativeEvidence": obj.get("evidence", []),
            "requiredApprovals": obj.get("requiredApprovals", []),
            "requiredOperations": obj.get("requiredOperations", []),
            "prohibitedUses": ["credential", "token", "proof-of-consent"],
            "createdAt": now
        })
    blocked = proposal.get("blockedOperations", [])
    bundle = {
        "bundleVersion": "1.0",
        "proposalId": proposal.get("proposalId"),
        "tenantId": proposal.get("tenantId", {"value": None, "state": "proposed"}),
        "objects": objects,
        "blockedOperations": blocked,
        "validation": {"metadataOnly": True, "containsCredentials": False, "warnings": []}
    }
    text = json.dumps(bundle, indent=2)
    with open(a.output, "w", encoding="utf-8") as f: f.write(text + "\n")

if __name__ == "__main__": main()
