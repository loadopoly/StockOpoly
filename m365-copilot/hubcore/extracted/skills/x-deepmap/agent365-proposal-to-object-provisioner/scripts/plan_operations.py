#!/usr/bin/env python3
"""Create a deterministic operation plan from proposal and detection JSON."""
import argparse, json

ORDER = ["environment", "application", "servicePrincipal", "owners", "grants", "oauthConnection", "mcpRegistration", "binding", "manifest", "verification"]

def main():
    p = argparse.ArgumentParser()
    p.add_argument("proposal")
    p.add_argument("detection")
    p.add_argument("-o", "--output")
    a = p.parse_args()
    with open(a.proposal, encoding="utf-8") as f: proposal = json.load(f)
    with open(a.detection, encoding="utf-8") as f: detection = json.load(f)
    classifications = detection.get("classifications", {})
    operations, previous = [], None
    for kind in ORDER:
        state = classifications.get(kind, "pending-detection")
        action = "reuse" if state in ("reuse-exact", "reuse-compatible") else "create" if state == "create-required" else "blocked"
        op = {"operationId": f"op-{len(operations)+1:02d}-{kind}", "kind": kind, "classification": state, "action": action,
              "dependsOn": [previous] if previous else [], "confirmed": False,
              "target": proposal.get(kind) or proposal.get({"application":"entraApplication", "oauthConnection":"oauthConnection"}.get(kind, kind))}
        operations.append(op)
        previous = op["operationId"]
    output = {"proposalId": proposal.get("proposalId"), "operations": operations}
    text = json.dumps(output, indent=2)
    if a.output:
        with open(a.output, "w", encoding="utf-8") as f: f.write(text + "\n")
    else: print(text)

if __name__ == "__main__": main()
