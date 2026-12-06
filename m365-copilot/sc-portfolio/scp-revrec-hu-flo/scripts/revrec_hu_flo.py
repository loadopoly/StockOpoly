import json
print(json.dumps({
    "ok": True,
    "stage": "scp-revrec-hu-flo",
    "revRecCleanupUsd": 25000000,
    "floBenefitUsd": 2200000,
    "pilots": {"loadExceptions": "GA02", "huLookupEwm": "GA02", "huLookupWm": "TX03", "linehaulScanning": "Houston"}
}))
