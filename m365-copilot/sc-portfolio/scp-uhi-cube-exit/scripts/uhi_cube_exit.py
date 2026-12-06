import json
print(json.dumps({
    "ok": True,
    "stage": "scp-uhi-cube-exit",
    "ca20Poppy": {"targetReliefCube": "450K-500K", "fw43OverstockCube": 507000, "thresholdsWeeks": {"domestic": 8, "import": 20}},
    "deepStorageExit": {"valueUsd": 11400000, "cube": 6850000, "trailersAvoidedRange": "130-270", "annualCostRangeUsd": "3.2M-6.4M"}
}))
