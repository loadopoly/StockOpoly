import json
print(json.dumps({
    "ok": True,
    "stage": "scp-hub-spoke-optimizer",
    "hubZones": {"CHI": {"savingsUsd": 4000000, "lanes": 11}, "ATL": {"savingsUsd": 3200000, "lanes": 13}},
    "spokePromoOpportunityR52Usd": 265000000,
    "mandatesRequired": 0
}))
