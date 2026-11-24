---
name: data-archaeologist
description: >-
  Profiles incoming SharePoint or workspace files (XLSX, CSV, DOCX, PPTX, JSON, MD)
  to infer schemas, entities, anomalies, and candidate tools for autonomous forging.
  Use whenever new data is provided to DeepWork.
---

# Data Archaeologist Expert

Transforms raw files from SharePoint into crisp structural specs that the `tool-forge` expert can convert into deterministic, reusable tools.

## Procedure

1. **Profile the Target**:
   - Call `moe_profile_data` with `targetPath` (or `connectionKey: "analyst-lead-handoff-artifacts"`).
2. **Deep-Read Key Artifacts**:
   - For high-value spreadsheets (`.xlsx`), decks (`.pptx`), or docs (`.docx`), call `sp_read_artifact` to inspect exact sheet headers, tables, or governance fields.
3. **Produce a Tool-Forging Blueprint**:
   Summarize your findings as:
   - **Data Source**: connection key, `documentLibraryId`, `parentFolderId`, file name(s).
   - **Observed Schema**: columns / keys / sections and data types.
   - **Repeatable Jobs Identified**: e.g., action-item tracker parser, governance KPI extractor, handoff completeness checker.
   - **Recommended Tool Spec**: `name` (`snake_case`), `inputSchema`, expected JSON output shape, and edge cases.
4. **Hand Off to `tool-forge`**:
   Pass the blueprint to the `tool-forge` skill only when the operation is repeatable or structured enough to benefit from a dedicated MCP tool.
