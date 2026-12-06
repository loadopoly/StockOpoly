#!/usr/bin/env python3
"""Stage 7: Deep Framework & Graph Network Attribution + Autonomous Capability Synthesizer (stdlib only)."""
from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Any, Dict, List

NODES: List[Dict[str, Any]] = [
    {"id": "SUP-TIER2-RESIN", "label": "Sub-Tier Raw / Resin / Port Congestion", "directM": 4.2, "otifBps": 65},
    {"id": "IFC-LAX-POPPY", "label": "IFC Inbound X-Dock & Chino/Poppy Flow", "directM": 4.9, "otifBps": 70},
    {"id": "KIT-FLEX-TX03", "label": "Cross-Plant Kit / FlexLogic Reservation", "directM": 2.2, "otifBps": 180},
    {"id": "PLANT-IL31-TX77", "label": "Multi-Building Plant ID KBDs (PA50/TX77/IL31/CA51)", "directM": 1.1, "otifBps": 140},
    {"id": "PROMO-R52-265M", "label": "Spoke Promo Critical Mass (>=4 WOS, $265M R52)", "directM": 14.5, "otifBps": 165},
    {"id": "LH-5CAMPUS-12.7M", "label": "5-Campus Linehaul Consolidation ($12.7M)", "directM": 12.7, "otifBps": 95},
    {"id": "UHI-MONROE-CHINO", "label": "UHI (8W/20W) & Deep Storage Trailer Exit", "directM": 6.4, "otifBps": 55},
    {"id": "EXEC-JENNIFER-BR024", "label": "Jennifer 4-Wall Voice (BR-024) & Aged STO ForK", "directM": 3.8, "otifBps": 120},
    {"id": "REVREC-HU-27.2M", "label": "RevRec ($25M) + HU Lookup + FLO Routing ($2.2M)", "directM": 27.2, "otifBps": 85},
    {"id": "NORTHSTAR-OTIF-WC", "label": "FY30 North Star ($12.5B / 95% OTIF / 5.5x Turns)", "directM": 18.0, "otifBps": 210},
]

EDGES: List[Dict[str, Any]] = [
    {"from": "SUP-TIER2-RESIN", "to": "IFC-LAX-POPPY", "weight": 0.72, "shadowPriceM": 4.8},
    {"from": "IFC-LAX-POPPY", "to": "KIT-FLEX-TX03", "weight": 0.68, "shadowPriceM": 6.1},
    {"from": "IFC-LAX-POPPY", "to": "UHI-MONROE-CHINO", "weight": 0.76, "shadowPriceM": 7.9},
    {"from": "KIT-FLEX-TX03", "to": "PLANT-IL31-TX77", "weight": 0.91, "shadowPriceM": 18.4},
    {"from": "PLANT-IL31-TX77", "to": "PROMO-R52-265M", "weight": 0.84, "shadowPriceM": 15.2},
    {"from": "PROMO-R52-265M", "to": "LH-5CAMPUS-12.7M", "weight": 0.88, "shadowPriceM": 12.7},
    {"from": "UHI-MONROE-CHINO", "to": "LH-5CAMPUS-12.7M", "weight": 0.61, "shadowPriceM": 6.4},
    {"from": "LH-5CAMPUS-12.7M", "to": "EXEC-JENNIFER-BR024", "weight": 0.64, "shadowPriceM": 5.3},
    {"from": "EXEC-JENNIFER-BR024", "to": "REVREC-HU-27.2M", "weight": 0.85, "shadowPriceM": 16.8},
    {"from": "REVREC-HU-27.2M", "to": "NORTHSTAR-OTIF-WC", "weight": 0.90, "shadowPriceM": 22.0},
    {"from": "PROMO-R52-265M", "to": "NORTHSTAR-OTIF-WC", "weight": 0.78, "shadowPriceM": 19.5},
]


def evaluate_graph_attribution(origin_node: str = "KIT-FLEX-TX03", shock_pct: float = 25.0, damping_alpha: float = 0.78) -> Dict[str, Any]:
    origin = (origin_node or "KIT-FLEX-TX03").strip().upper()
    alpha = max(0.1, min(0.95, float(damping_alpha or 0.78)))
    scale = max(0.05, float(shock_pct or 25.0) / 25.0)

    node_map = {n["id"]: n for n in NODES}
    if origin not in node_map:
        origin = "KIT-FLEX-TX03"

    # Compute hop distances from origin via BFS + multiplicative path weights
    downstream_reach: Dict[str, float] = {n["id"]: 0.0 for n in NODES}
    downstream_reach[origin] = 1.0
    for _hop in range(len(NODES)):
        updated = dict(downstream_reach)
        for e in EDGES:
            u, v, w = e["from"], e["to"], float(e["weight"])
            cand = downstream_reach[u] * w * alpha
            if cand > updated[v]:
                updated[v] = cand
        downstream_reach = updated

    # Backward recursive Shapley marginal systemic value across DAG
    direct = {n["id"]: float(n["directM"]) for n in NODES}
    systemic: Dict[str, float] = dict(direct)
    for _ in range(len(NODES)):
        for n in NODES:
            nid = n["id"]
            child_sum = sum(float(e["weight"]) * alpha * systemic[e["to"]] for e in EDGES if e["from"] == nid)
            systemic[nid] = round(direct[nid] + child_sum, 2)

    attributions: List[Dict[str, Any]] = []
    total_attr_m = 0.0
    total_otif_bps = 0.0
    for n in NODES:
        nid = n["id"]
        reach = round(downstream_reach[nid], 4)
        eff_val = round(systemic[nid] * (0.45 + 0.55 * reach) * scale, 2)
        amp = round(systemic[nid] / max(0.1, direct[nid]), 2)
        otif_contrib = round(float(n["otifBps"]) * (0.35 + 0.65 * reach) * scale, 1)
        if reach > 0.0:
            total_attr_m += round(direct[nid] * reach * scale, 2)
            total_otif_bps += round(float(n["otifBps"]) * reach * scale, 1)
        attributions.append({
            "nodeId": nid,
            "label": n["label"],
            "directValueM": direct[nid],
            "attributedSystemicValueM": systemic[nid],
            "shockPropagatedImpactM": eff_val,
            "amplificationFactor": amp,
            "reachFromOrigin": reach,
            "otifImpactBps": otif_contrib,
        })

    ranked_edges = sorted(EDGES, key=lambda x: float(x["shadowPriceM"]), reverse=True)
    keystone = f"{ranked_edges[0]['from']}->{ranked_edges[0]['to']}"
    synthesized = [
        {
            "capabilityId": "scn.subtier-contagion-shield",
            "title": "Sub-Tier Contagion Early Warning & Dynamic Pre-Stocking Shield",
            "targetProblem": "Tier-2 resin/port disruptions compounding into 8W/20W UHI overstock & stockouts",
            "triggerMotif": "SUP-TIER2-RESIN -> IFC-LAX-POPPY -> KIT-FLEX-TX03 (3-hop Katz cascade)",
            "projectedAnnualValueM": 14.8,
            "otifProtectedBps": 185,
            "mandatesRequired": 0,
            "contractDraft": {"domain": "subtier-risk", "action": "subtier.contagion.reroute", "route": "/api/v1/osq/portfolio/graph-attribution"},
        },
        {
            "capabilityId": "scn.working-capital-otif-frontier",
            "title": "Joint Working-Capital <-> OTIF Pareto Frontier Optimizer",
            "targetProblem": "Inventory reduction (5.5 Turns / UHI exit) fighting 95% OTIF & Promo Critical Mass",
            "triggerMotif": "UHI-MONROE-CHINO <-> PROMO-R52-265M -> NORTHSTAR-OTIF-WC",
            "projectedAnnualValueM": 21.4,
            "otifProtectedBps": 165,
            "mandatesRequired": 0,
            "contractDraft": {"domain": "pareto-capital-otif", "action": "portfolio.hub.optimize", "route": "/api/v1/osq/portfolio/hub-optimize"},
        },
        {
            "capabilityId": "scn.autonomous-backhaul-symbiosis",
            "title": "Autonomous Multi-Campus Backhaul, Vendor Pickup & Carbon Symbiosis",
            "targetProblem": "Empty milk-run backhauls & 54% linehaul utilization prior to spoke critical mass",
            "triggerMotif": "LH-5CAMPUS-12.7M <-> SVEEDLY-RELAY-0.5X -> FLEET-TAM-90PCT",
            "projectedAnnualValueM": 9.6,
            "otifProtectedBps": 95,
            "mandatesRequired": 0,
            "contractDraft": {"domain": "fleet-symbiosis", "action": "sveedly.route.compute", "route": "/api/v1/osq/sveedly/route"},
        },
        {
            "capabilityId": "scn.self-healing-erp-digital-twin",
            "title": "Self-Healing ERP Digital Twin (Zero-Duplicate Pick + Cash-to-Dock Auto-Close)",
            "targetProblem": "Phantom QOH, STAGED_NOT_LOADED RevRec locks & voice outage duplicate picks",
            "triggerMotif": "EXEC-JENNIFER-BR024 -> REVREC-HU-27.2M -> NORTHSTAR-OTIF-WC",
            "projectedAnnualValueM": 27.2,
            "otifProtectedBps": 140,
            "mandatesRequired": 0,
            "contractDraft": {"domain": "self-healing-twin", "action": "portfolio.execution.guard", "route": "/api/v1/osq/portfolio/execution-guard"},
        },
    ]

    origin_row = next((a for a in attributions if a["nodeId"] == origin), attributions[0])
    return {
        "ok": True,
        "originNode": origin,
        "shockPct": shock_pct,
        "dampingAlpha": alpha,
        "originAmplificationFactor": origin_row["amplificationFactor"],
        "originSystemicValueM": origin_row["attributedSystemicValueM"],
        "cascadeExposedValueM": round(total_attr_m, 2),
        "projectedOtifGainBps": round(total_otif_bps, 1),
        "keystoneBottleneckEdge": keystone,
        "keystoneShadowPriceM": ranked_edges[0]["shadowPriceM"],
        "nodeAttributions": attributions,
        "edgeShadowPrices": ranked_edges[:6],
        "synthesizedCapabilities": synthesized,
        "mandatesRequired": 0,
    }


def main() -> int:
    origin = sys.argv[1] if len(sys.argv) > 1 else "KIT-FLEX-TX03"
    print(json.dumps(evaluate_graph_attribution(origin_node=origin), indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
