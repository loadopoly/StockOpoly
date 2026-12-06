import json
print(json.dumps({
    "ok": True,
    "stage": "scp-plant-cutover-kbd",
    "plants": ["PA50", "TX77", "IL31", "CA51"],
    "anaplanBenefitMillions": 1.1,
    "guards": ["mixed_po_515_cleared", "alt_flex_backorder_repoint", "edi_214_hubhdsupply", "fedex_ups_smoke"]
}))
