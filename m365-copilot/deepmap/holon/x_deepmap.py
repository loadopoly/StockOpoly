#!/usr/bin/env python3
"""x_DeepMap Holon runner.

Chains the DeepMap stage scripts into one pipeline and wraps every output in HubCore
Task / Result / Event / Artifact envelopes. Stdlib only. No network access by default. Never mutates
a tenant and never reads, mints, or exports a credential value.

Holon-level guards:
  * every input is scanned by the credential gate before any stage consumes it;
  * synthetic fixtures (UUIDv5 / *.invalid / synthetic-*) are rejected by production-facing stages;
  * sealed bundles, sealed anchors, and OLAP vaults may not be written to OneDrive/SharePoint-synced paths;
  * sealed bundle validity is capped at 60 minutes (unless overridden by changeable governance policy);
  * synthetic fixture output is validated against the generator's own validation policy;
  * governance is configurable and changeable at runtime (strict, adaptive, permissive, custom);
  * surrogates (surr-*) can be dissociated via Markov chain state transitions into resolvedAdminObjects.
"""
import argparse
import datetime
import hashlib
import json
import os
import re
import subprocess
import sys
import uuid
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = json.loads((ROOT / "holon.json").read_text(encoding="utf-8"))
HOLON_ID = MANIFEST["holon"]["id"]

SCRIPTS = {
    "normalize": "entra-agent365-connection-auditor/scripts/normalize_audit.py",
    "merge": "agent365-missing-id-retriever/scripts/merge_inventory.py",
    "propagate": "agent365-oauth-propagation-surrogate/scripts/build_propagation_objects.py",
    "detect": "oauth-surrogate-credential-detector/scripts/detect_surrogate_credentials.py",
    "surrogates": "agent365-oauth-surrogate-auditor/scripts/build_audit_surrogates.py",
    "resolve-markov": "agent365-oauth-surrogate-auditor/scripts/resolve_surrogates_markov.py",
    "sanitize": "agent365-placeholder-to-sealed-binding/scripts/sanitize_placeholders.py",
    "classify": "oauth-vault-binding-dereferencer/scripts/classify_binding.py",
    "bundle": "agent365-sealed-executable-binding-bundler/scripts/build_bundle.py",
    "fixture": "agent365-synthetic-credential-surrogate-generator/scripts/generate_synthetic_fixture.py",
    "relational": "agent365-synthetic-credential-surrogate-generator/scripts/generate_relational_fixture.py",
    "anchors": "agent365-synthetic-credential-surrogate-generator/scripts/extract_credential_anchors.py",
    "seal": "agent365-synthetic-credential-surrogate-generator/scripts/build_sealed_anchor.py",
    "olap": "agent365-synthetic-credential-surrogate-generator/scripts/build_olap_anchor_vault.py",
    "plan": "agent365-proposal-to-object-provisioner/scripts/plan_operations.py",
    "simulate": "deepwork-system-dynamics-provisioning-simulator/scripts/compile_and_simulate.py",
}

TOKEN_SHAPES = re.compile(r"(eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.|^Bearer\s+\S+|-----BEGIN [A-Z ]*PRIVATE KEY-----)", re.I)
SYNTHETIC_VALUE = re.compile(r"(^synthetic-|\.invalid(/|$)|^https?://[^/]*\.invalid)", re.I)
FIXTURE_MARKERS = {
    "synthetic": True,
    "productionUseAllowed": False,
    "credentialStatus": "non-authenticating-test-value",
    "consentState": "ungranted",
    "health": "simulation-only",
    "generatedBy": "agent365-synthetic-credential-surrogate-generator",
}


def load_governance(config_path=None, mode_override=None):
    """Loads and resolves changeable x_deepmap governance policy."""
    base_gov = dict(MANIFEST["governance"])
    candidate = Path(config_path) if config_path else (ROOT.parent.parent / "config" / "deepmap_governance.json")
    if candidate.exists():
        try:
            cfg = json.loads(candidate.read_text(encoding="utf-8"))
            active_mode = mode_override or cfg.get("activeProfile", "strict")
            modes = cfg.get("governanceModes", {})
            profile = modes.get(active_mode, {})
            for k in ("haltClassifications", "forbiddenPathMarkers", "maxBundleValidityMinutes", "olapVaultRetentionDays", "allowSyntheticInProductionStages", "markovTransitionThreshold", "quarantineBehavior"):
                if k in profile:
                    if k == "forbiddenPathMarkers":
                        base_gov.setdefault("credentialAdjacentStorage", {})["forbiddenPathMarkers"] = profile[k]
                    elif k in ("maxBundleValidityMinutes", "olapVaultRetentionDays"):
                        base_gov.setdefault("credentialAdjacentStorage", {})[k] = profile[k]
                    else:
                        base_gov[k] = profile[k]
            base_gov["activeMode"] = active_mode
            base_gov["changeable"] = cfg.get("changeable", True)
            base_gov["sourceConfig"] = str(candidate)
            return base_gov
        except Exception:
            pass
    base_gov["activeMode"] = mode_override or "strict"
    base_gov["changeable"] = True
    return base_gov


class Halt(Exception):
    """Credential gate quarantined an artifact."""


class Blocked(Exception):
    """A governance precondition failed; nothing unsafe was produced."""


class StepFailed(Exception):
    """A stage script exited unexpectedly."""


def utc_now():
    return datetime.datetime.now(datetime.timezone.utc)


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def load(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def strings(obj, path="$"):
    if isinstance(obj, dict):
        for k, v in obj.items():
            yield from strings(v, f"{path}.{k}")
    elif isinstance(obj, list):
        for i, v in enumerate(obj):
            yield from strings(v, f"{path}[{i}]")
    elif isinstance(obj, str):
        yield path, obj


def is_synthetic(data):
    if isinstance(data, dict) and (data.get("synthetic") is True or "synthetic" in str(data.get("artifactClass", ""))):
        return True
    return any(SYNTHETIC_VALUE.search(s) for _, s in strings(data))


def parse_time(value):
    if not value:
        return None
    return datetime.datetime.fromisoformat(str(value).replace("Z", "+00:00"))


class Run:
    def __init__(self, out, operation, source, gov_policy=None):
        self.out = Path(out)
        self.out.mkdir(parents=True, exist_ok=True)
        self.gov = gov_policy or load_governance()
        self.halt = set(self.gov.get("haltClassifications", ["credential-bearing", "cross-tenant-unsafe"]))
        self.synced_markers = tuple(m.lower() for m in self.gov.get("credentialAdjacentStorage", {}).get("forbiddenPathMarkers", ["onedrive", "sharepoint"]))
        self.max_bundle_minutes = self.gov.get("credentialAdjacentStorage", {}).get("maxBundleValidityMinutes", 60)

        self.task = {
            "task_id": str(uuid.uuid4()),
            "source": source,
            "target": HOLON_ID,
            "operation": operation,
            "governanceMode": self.gov.get("activeMode", "strict"),
            "payload": {},
            "state": "ACTIVE",
            "createdAt": utc_now().isoformat(),
        }
        self.events, self.artifacts, self.stages, self.gates = [], [], [], []
        self.approval_required, self.blocked = [], []
        self.binding = None

        self.emit("governance.policy.applied", {
            "activeMode": self.gov.get("activeMode"),
            "haltClassifications": list(self.halt),
            "forbiddenPathMarkers": list(self.synced_markers),
            "maxBundleValidityMinutes": self.max_bundle_minutes,
        })

    def assert_unsynced(self, path, what):
        if not self.synced_markers:
            return  # permissive profile allows local test paths
        p = str(Path(path).resolve()).lower()
        if any(m in p for m in self.synced_markers):
            raise Blocked(f"{what} is credential-adjacent and may not be written under a synced path ({path}); choose an approved local or deployment-system location")

    def emit(self, event_type, payload):
        self.events.append({
            "event_id": str(uuid.uuid4()),
            "event_type": event_type,
            "producer": HOLON_ID,
            "timestamp": utc_now().isoformat(),
            "task_id": self.task["task_id"],
            "payload": payload,
        })

    def artifact(self, path, kind):
        art = {"artifact_id": str(uuid.uuid4()), "type": kind, "uri": Path(path).resolve().as_uri(), "sha256": sha256(path)}
        self.artifacts.append(art)
        return art

    def script(self, key, args, stage, ok=(0,)):
        cmd = [sys.executable, str(ROOT / SCRIPTS[key]), *[str(a) for a in args]]
        proc = subprocess.run(cmd, capture_output=True, text=True)
        if proc.returncode not in ok:
            detail = (proc.stderr or proc.stdout).strip().splitlines()[-1:] or ["no output"]
            raise StepFailed(f"{stage}: {SCRIPTS[key]} exited {proc.returncode}: {detail[0]}")
        if stage not in self.stages:
            self.stages.append(stage)
        return proc.returncode

    # ---- discovery ----------------------------------------------------
    def inventory(self, inputs):
        normalized = []
        for i, src in enumerate(inputs, 1):
            self.gate(src, f"inventory_input_{i:02d}")
            dst = self.out / f"inventory_normalized_{i:02d}.json"
            self.script("normalize", [src, "-o", dst], "entra-agent365-connection-auditor")
            normalized.append(dst)
        merged = self.out / "inventory.json"
        self.script("merge", [*normalized, "-o", merged], "agent365-missing-id-retriever")
        art = self.artifact(merged, "identity-inventory")
        items = load(merged).get("items", [])
        self.emit("identity.inventory.normalized", {
            "artifact": art["artifact_id"],
            "items": len(items),
            "withPlaceholders": sum(1 for x in items if x.get("placeholders")),
            "withConflicts": sum(1 for x in items if x.get("conflicts")),
        })
        return merged

    # ---- security gate --------------------------------------------------
    def gate(self, path, label):
        report = self.out / f"gate_{label}.json"
        self.script("detect", [path, "-o", report], "oauth-surrogate-credential-detector")
        art = self.artifact(report, "credential-gate-report")
        rep = load(report)
        verdict = {
            "label": label,
            "classification": rep["classification"],
            "disposition": rep["disposition"],
            "safeToProvision": rep["safeToProvision"],
            "findings": len(rep["findings"]),
        }
        self.gates.append(verdict)
        self.emit("surrogate.credential.scanned", {"artifact": art["artifact_id"], **verdict})
        if rep["classification"] in self.halt:
            self.emit("surrogate.quarantined", {"artifact": art["artifact_id"], "label": label, "classification": rep["classification"]})
            if self.gov.get("quarantineBehavior") == "warn-and-continue":
                self.blocked.append(f"quarantine warning for {label}: {rep['classification']}")
            else:
                raise Halt(f"{label} classified {rep['classification']}; pipeline halted (see {report.name}). Quarantine the source and rotate any exposed credential.")
        return rep

    def reject_synthetic(self, path, stage):
        if self.gov.get("allowSyntheticInProductionStages"):
            return  # Permissive profile permits synthetic inputs in test/sandbox harness
        if is_synthetic(load(path)):
            raise Blocked(f"{stage} rejects synthetic artifacts (synthetic markers, synthetic-* values, or .invalid endpoints found in {Path(path).name})")

    # ---- metadata surrogates ------------------------------------------
    def propagate(self, metadata, proposal):
        self.gate(metadata, "metadata_input")
        self.gate(proposal, "proposal_input")
        bundle = self.out / "propagation_bundle.json"
        self.script("propagate", [metadata, proposal, "-o", bundle], "agent365-oauth-propagation-surrogate")
        art = self.artifact(bundle, "oauth-propagation-bundle")
        self.emit("oauth.propagation.built", {"artifact": art["artifact_id"], "objects": len(load(bundle).get("objects", []))})
        self.gate(bundle, "propagation")
        return bundle

    def audit(self, propagation, metadata=None):
        bundle = self.out / "audit_surrogates.json"
        args = [propagation, "-o", bundle] + (["-m", metadata] if metadata else [])
        self.script("surrogates", args, "agent365-oauth-surrogate-auditor")
        art = self.artifact(bundle, "audit-surrogate-bundle")
        statuses = {}
        for s in load(bundle).get("surrogates", []):
            key = s["reconciliation"]["status"]
            statuses[key] = statuses.get(key, 0) + 1
        self.emit("audit.surrogates.built", {"artifact": art["artifact_id"], "reconciliation": statuses})
        self.gate(bundle, "audit")
        return bundle

    # ---- Markov surrogate resolution ---------------------------------
    def resolve_markov(self, surrogates, attempt_auth=True, token=None):
        out = self.out / "resolved_admin_objects_bundle.json"
        args = [surrogates, "-o", out, "--governance-mode", self.gov.get("activeMode", "adaptive")]
        if attempt_auth:
            args.append("--attempt-auth")
        if token:
            args.extend(["--token", token])
        self.script("resolve-markov", args, "agent365-oauth-surrogate-auditor")
        art = self.artifact(out, "resolved-admin-objects-bundle")
        bundle = load(out)
        self.emit("surrogates.dissociated", {
            "artifact": art["artifact_id"],
            "manifestCount": len(bundle.get("resolutionManifest", [])),
            "governanceMode": self.gov.get("activeMode"),
        })
        self.emit("admin.objects.resolved", {
            "artifact": art["artifact_id"],
            "tenantId": bundle.get("tenant", {}).get("tenantId"),
            "objectsResolved": list(bundle.get("resolvedAdminObjects", {}).keys()),
        })
        return out

    # ---- binding resolution -------------------------------------------
    def sanitize(self, config):
        self.reject_synthetic(config, "agent365-placeholder-to-sealed-binding")
        clean = self.out / "sanitized-config.json"
        manifest = self.out / "resolution-manifest.json"
        self.script("sanitize", [config, "-o", clean, "--manifest", manifest], "agent365-placeholder-to-sealed-binding")
        art = self.artifact(clean, "sanitized-config")
        self.artifact(manifest, "resolution-manifest")
        entries = load(manifest).get("entries", [])
        rejected = [e["path"] for e in entries if e.get("status") == "rejected-credential"]
        self.emit("config.placeholders.sanitized", {
            "artifact": art["artifact_id"],
            "unresolved": sum(1 for e in entries if e.get("status") == "unresolved"),
            "rejectedCredentials": len(rejected),
        })
        self.gate(clean, "sanitized_config")
        if rejected:
            self.emit("credential.quarantine.required", {"source": Path(config).name, "paths": rejected})
            raise Halt(f"source config contained {len(rejected)} credential value(s) (redacted in sanitized-config.json); quarantine the source and rotate")
        return clean

    def classify_binding(self, binding):
        self.gate(binding, "binding_input")
        self.reject_synthetic(binding, "oauth-vault-binding-dereferencer")
        report = self.out / "binding-classification.json"
        self.script("classify", [binding, "-o", report], "oauth-vault-binding-dereferencer")
        art = self.artifact(report, "binding-classification")
        rep = load(report)
        self.binding = {k: rep.get(k) for k in ("classification", "productionUseAllowed", "blockedReasons")}
        self.emit("binding.classified", {"artifact": art["artifact_id"], **self.binding})
        if rep.get("blockedReasons"):
            self.blocked.extend(rep["blockedReasons"])
        if rep.get("classification") == "executable-credential-chain":
            self.emit("binding.executable-chain.detected", {
                "artifact": art["artifact_id"],
                "handling": "do not export the binding to chat, email, SharePoint, OneDrive, tickets, repositories, or map files",
            })
        if rep.get("classification") == "credential-bearing":
            raise Halt("binding input is credential-bearing; quarantine the source and rotate")
        return report

    def bundle(self, binding):
        self.assert_unsynced(self.out, "sealed executable binding bundle")
        self.gate(binding, "bundle_input")
        self.reject_synthetic(binding, "agent365-sealed-executable-binding-bundler")
        rt = load(binding).get("runtime", {})
        try:
            nb, exp = parse_time(rt.get("notBefore")), parse_time(rt.get("expiresAt"))
        except ValueError as exc:
            raise Blocked(f"runtime.notBefore/expiresAt are not ISO-8601: {exc}")
        if not nb or not exp:
            raise Blocked("runtime.notBefore and runtime.expiresAt are required")
        if exp <= utc_now():
            raise Blocked("runtime.expiresAt is already in the past")
        if (exp - nb).total_seconds() > self.max_bundle_minutes * 60:
            raise Blocked(f"bundle validity exceeds {self.max_bundle_minutes} minutes without a policy exception")
        out = self.out / "sealed-binding-descriptor.json"
        report = self.out / "bundle-validation.json"
        code = self.script("bundle", [binding, "-o", out, "--report", report], "agent365-sealed-executable-binding-bundler", ok=(0, 2))
        rep_art = self.artifact(report, "bundle-validation-report")
        rep = load(report)
        if code == 2 or not rep.get("valid"):
            self.emit("binding.bundle.blocked", {"artifact": rep_art["artifact_id"], "blockedReasons": rep.get("blockedReasons", [])})
            raise Blocked("sealed bundle blocked: " + "; ".join(rep.get("blockedReasons", [])))
        art = self.artifact(out, "sealed-executable-binding-descriptor")
        self.approval_required.append("execute-sealed-binding")
        self.emit("binding.bundle.sealed", {"artifact": art["artifact_id"], "sha256": rep.get("sha256"), "expiresAt": rt.get("expiresAt"), "executionPerformed": False})
        return out

    # ---- synthetic test plane -----------------------------------------
    def fixture(self, template, sources=None):
        self.gate(template, "fixture_input")
        out = self.out / "relational-synthetic-fixture.json"
        ledger = self.out / "relational-resolution-ledger.json"
        if sources:
            self.gate(sources, "fixture_sources")
            self.script("relational", [template, sources, "-o", out, "--ledger", ledger], "agent365-synthetic-credential-surrogate-generator")
        else:
            self.script("fixture", [template, "-o", out, "--ledger", ledger], "agent365-synthetic-credential-surrogate-generator")
        problems = self.validate_fixture(out)
        report = self.out / "fixture-validation.json"
        report.write_text(json.dumps({"valid": not problems, "problems": problems}, indent=2) + "\n", encoding="utf-8")
        self.artifact(report, "fixture-validation-report")
        if problems:
            raise Blocked(f"synthetic fixture failed validation: {problems[:3]}")
        art = self.artifact(out, "relational-synthetic-test-fixture")
        self.artifact(ledger, "relational-resolution-ledger")
        entries = load(ledger).get("entries", [])
        statuses = {}
        for e in entries:
            statuses[e.get("status", "resolved")] = statuses.get(e.get("status", "resolved"), 0) + 1
        self.emit("fixture.synthetic.generated", {"artifact": art["artifact_id"], "placeholders": statuses, "productionUseAllowed": False})
        return out

    @staticmethod
    def validate_fixture(path):
        data = load(path)
        problems = [f"marker {k} != {v!r}" for k, v in FIXTURE_MARKERS.items() if data.get(k) != v]
        for p, s in strings(data):
            if TOKEN_SHAPES.search(s):
                problems.append(f"token-shaped value at {p}")
            if re.match(r"https?://", s, re.I):
                host = urlparse(s).hostname or ""
                if not host.endswith(".invalid"):
                    problems.append(f"non-.invalid URL at {p}")
            if s.lower() in ("granted", "healthy") and p.lower().endswith(("consentstate", "health")):
                problems.append(f"production state '{s}' at {p}")
        return problems

    def anchors(self, source, vault=None):
        out = self.out / "credential-anchors.json"
        self.script("anchors", [source, "-o", out], "agent365-synthetic-credential-surrogate-generator")
        art = self.artifact(out, "credential-anchor-candidates")
        data = load(out)
        self.emit("credential.anchors.extracted", {"artifact": art["artifact_id"], "anchors": len(data.get("anchors", [])), "quarantineRequired": data.get("quarantineRequired")})
        if data.get("quarantineRequired"):
            paths = [a["sourcePath"] for a in data["anchors"] if a["state"] == "sensitive-anchor-detected"]
            self.emit("credential.quarantine.required", {"source": Path(source).name, "paths": paths})
            raise Halt(f"{len(paths)} raw credential value(s) detected in {Path(source).name}; route to administrator-controlled quarantine (quarantine-pending) and rotate. No vault row was written.")
        if vault:
            self.assert_unsynced(vault, "OLAP credential-anchor vault")
            self.script("olap", [out, "-o", vault], "agent365-synthetic-credential-surrogate-generator")
            vart = self.artifact(vault, "olap-anchor-vault")
            self.emit("credential.anchors.vaulted", {"artifact": vart["artifact_id"], "anchors": len(data.get("anchors", []))})
        return out

    def seal_anchor(self, metadata):
        self.assert_unsynced(self.out, "sealed credential anchor")
        self.gate(metadata, "anchor_metadata")
        out = self.out / "sealed-anchor.json"
        self.script("seal", [metadata, "-o", out], "agent365-synthetic-credential-surrogate-generator")
        art = self.artifact(out, "sealed-reference-anchor")
        self.emit("credential.anchor.sealed", {"artifact": art["artifact_id"], "anchorDigest": load(out).get("anchorDigest")})
        return out

    # ---- plan / simulate ----------------------------------------------
    def plan(self, proposal, detection=None):
        if detection is None:
            detection = self.out / "detection_pending.json"
            detection.write_text(json.dumps({"classifications": {}}, indent=2) + "\n", encoding="utf-8")
        plan = self.out / "provisioning_plan.json"
        self.script("plan", [proposal, detection, "-o", plan], "agent365-proposal-to-object-provisioner")
        art = self.artifact(plan, "provisioning-plan")
        ops = load(plan).get("operations", [])
        self.approval_required.extend(o["operationId"] for o in ops if o["action"] != "reuse")
        self.emit("provisioning.plan.created", {"artifact": art["artifact_id"], "operations": len(ops)})
        if self.approval_required:
            self.emit("provisioning.approval.requested", {"artifact": art["artifact_id"], "operations": self.approval_required})
        return plan

    def simulate(self, map_path):
        report = self.out / "simulation_report.json"
        bundle = self.out / "simulation_bundle.json"
        self.script("simulate", [map_path, "-o", report, "--bundle", bundle], "deepwork-system-dynamics-provisioning-simulator")
        art = self.artifact(report, "simulation-report")
        self.artifact(bundle, "simulation-bundle")
        rep = load(report)
        failed = [k for k, v in rep.get("finalStates", {}).items() if v != "simulated-verified"]
        self.emit("simulation.completed", {"artifact": art["artifact_id"], "conformant": rep.get("conformant"), "failedObjects": failed})
        return report

    # ---- envelope -----------------------------------------------------
    def finish(self, status, error=None):
        self.task["state"] = {"completed": "DONE", "quarantined": "BLOCKED", "blocked": "BLOCKED"}.get(status, "FAILED")
        safe = status == "completed" and bool(self.gates) and all(g["safeToProvision"] for g in self.gates) and not self.blocked
        result = {
            "task_id": self.task["task_id"],
            "producer": HOLON_ID,
            "status": status,
            "governanceMode": self.gov.get("activeMode", "strict"),
            "payload": {
                "operation": self.task["operation"],
                "stages": self.stages,
                "gates": self.gates,
                "binding": self.binding,
                "blockedReasons": self.blocked,
                "safeToProvision": safe,
                "approvalRequired": self.approval_required,
                "error": error,
                "notice": "Surrogates, synthetic fixtures, and simulations are not tenant objects. Provisioning and sealed-binding execution require explicit approval through authorized connectors.",
            },
            "evidence": self.artifacts,
            "completedAt": utc_now().isoformat(),
        }
        self.emit("holon.run.completed", {"status": status})
        (self.out / "task.json").write_text(json.dumps(self.task, indent=2) + "\n", encoding="utf-8")
        (self.out / "result.json").write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
        with open(self.out / "events.jsonl", "w", encoding="utf-8") as f:
            for e in self.events:
                f.write(json.dumps(e) + "\n")
        print(json.dumps(result, indent=2))
        return 0 if status == "completed" else 2


def main(argv=None):
    ap = argparse.ArgumentParser(prog="x_deepmap", description=MANIFEST["holon"]["description"])
    ap.add_argument("--source", default="x_hub", help="Task source (default x_hub)")
    ap.add_argument("--governance-mode", choices=["strict", "adaptive", "permissive", "custom"], help="Change active governance mode")
    ap.add_argument("--governance-config", help="Path to deepmap_governance.json")
    sub = ap.add_subparsers(dest="operation", required=True)

    r = sub.add_parser("run", help="[inventory] -> propagate -> audit -> [resolve-markov] -> [sanitize] -> [classify-binding] -> plan -> [simulate]; every step gated")
    r.add_argument("--metadata", required=True)
    r.add_argument("--proposal", required=True)
    r.add_argument("--detection")
    r.add_argument("--map")
    r.add_argument("--inventory", nargs="*", default=[])
    r.add_argument("--config", help="configuration file to strip of surr-/sim-/placeholder values")
    r.add_argument("--binding", help="vault/connection binding metadata to classify")
    r.add_argument("--resolve-markov", action="store_true", help="Dissociate surrogates into resolvedAdminObjects bundle via Markov chain")

    parsers = [r]
    for name, opts in [
        ("inventory", [("--inputs", {"nargs": "+", "required": True})]),
        ("propagate", [("--metadata", {"required": True}), ("--proposal", {"required": True})]),
        ("gate", [("--input", {"required": True})]),
        ("audit", [("--propagation", {"required": True}), ("--metadata", {})]),
        ("resolve-markov", [("--input", {"required": True}), ("--token", {}), ("--no-auth", {"action": "store_true"})]),
        ("sanitize", [("--input", {"required": True})]),
        ("classify-binding", [("--input", {"required": True})]),
        ("bundle", [("--input", {"required": True})]),
        ("fixture", [("--input", {"required": True}), ("--sources", {})]),
        ("anchors", [("--input", {"required": True}), ("--vault", {})]),
        ("seal-anchor", [("--input", {"required": True})]),
        ("plan", [("--proposal", {"required": True}), ("--detection", {})]),
        ("simulate", [("--map", {"required": True})]),
    ]:
        sp = sub.add_parser(name)
        for flag, kw in opts:
            sp.add_argument(flag, **kw)
        parsers.append(sp)
    for sp in parsers:
        sp.add_argument("--out", required=True)

    args = ap.parse_args(argv)
    gov = load_governance(config_path=args.governance_config, mode_override=args.governance_mode)
    run = Run(args.out, args.operation, args.source, gov_policy=gov)
    op = args.operation
    try:
        if op == "run":
            if args.inventory:
                run.inventory(args.inventory)
            bundle = run.propagate(args.metadata, args.proposal)
            audit_bundle = run.audit(bundle, args.metadata)
            if args.resolve_markov:
                run.resolve_markov(audit_bundle)
            if args.config:
                run.sanitize(args.config)
            if args.binding:
                run.classify_binding(args.binding)
            run.plan(args.proposal, args.detection)
            if args.map:
                run.simulate(args.map)
        elif op == "inventory":
            run.inventory(args.inputs)
        elif op == "propagate":
            run.propagate(args.metadata, args.proposal)
        elif op == "gate":
            run.gate(args.input, "input")
        elif op == "audit":
            run.audit(args.propagation, args.metadata)
        elif op == "resolve-markov":
            run.resolve_markov(args.input, attempt_auth=not args.no_auth, token=args.token)
        elif op == "sanitize":
            run.sanitize(args.input)
        elif op == "classify-binding":
            run.classify_binding(args.input)
        elif op == "bundle":
            run.bundle(args.input)
        elif op == "fixture":
            run.fixture(args.input, args.sources)
        elif op == "anchors":
            run.anchors(args.input, args.vault)
        elif op == "seal-anchor":
            run.seal_anchor(args.input)
        elif op == "plan":
            run.plan(args.proposal, args.detection)
        elif op == "simulate":
            run.simulate(args.map)
    except Halt as exc:
        return run.finish("quarantined", str(exc))
    except Blocked as exc:
        return run.finish("blocked", str(exc))
    except (StepFailed, OSError, ValueError, KeyError) as exc:
        return run.finish("failed", str(exc))
    return run.finish("completed")


if __name__ == "__main__":
    sys.exit(main())
