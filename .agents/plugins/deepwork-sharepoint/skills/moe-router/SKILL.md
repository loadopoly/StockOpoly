---
name: moe-router
description: >-
  Sparse Mixture-of-Experts (MoE) routing and orchestration runbook for DeepWork,
  coordinating BizChat / M365 Copilot, SharePoint MCP, Desktop Commander MCP,
  Data Archaeology, Autonomous Tool Forging, and Verification.
---

# DeepWork MoE Router

Orchestrates 6 specialist experts with sparse activation so only relevant skills and tools enter context.

## Expert Routing Table

Read [config/moe_experts.json](../../../../config/moe_experts.json) for declarative triggers:

| Signal / Intent | Primary Expert Skill | Key MCP Tools |
| :--- | :--- | :--- |
| BizChat / M365 Copilot prompts, declarative agents, Teams/Outlook grounding | `bizchat-m365-copilot` | `sp_upload_from_url`, `sp_check_operation_status`, `sp_write_artifact` |
| SharePoint browsing, folder creation, async URL copy, reading/writing artifacts | `sharepoint-connector` | `sp_list_connections`, `sp_list_items`, `sp_create_folder`, `sp_read_artifact` |
| Local file search, surgical `edit_block` diffs, guarded shell/process execution | `desktop-commander` | `get_config`, `list_directory`, `start_search`, `read_file`, `edit_block`, `start_process` |
| New XLSX/PPTX/DOCX/PDF/CSV/JSON data dropped in SharePoint or workspace | `data-archaeologist` | `moe_profile_data`, `sp_read_artifact` |
| Repetitive extraction, transformation, KPI calculation, or validation logic needed | `tool-forge` | `moe_forge_tool`, `moe_list_forged_tools` |
| Smoke-testing forged tools, auditing writes, checking unregistered libraries or config changes | `verifier-governor` | `moe_list_forged_tools`, `get_config`, `scripts/verify_deepwork.ps1` |

## Autonomous End-to-End Flow

1. **Accumulate**: Stage cross-site SharePoint/OneDrive files via BizChat Work IQ or `sp_upload_from_url` → verbatim `operationToken` → `sp_check_operation_status`.
2. **Explore Locally**: Use `desktop-commander` (`list_directory`, `start_search`, `read_file`) to inspect synced artifacts and workspace configs.
3. **Profile**: Call `moe_profile_data` on the incoming file(s).
4. **Forge & Hot-Integrate**: Check `moe_list_forged_tools` first; if needed, invoke `moe_forge_tool` to synthesize, validate, and hot-expose a new MCP tool + `SKILL.md`.
5. **Verify**: Invoke the newly forged tool directly via MCP and run `scripts/verify_deepwork.ps1`.
6. **Publish Back to BizChat**: Write executive handoff artifacts into `Analyst Lead Handoff Artifacts` (`sp_write_artifact`) for immediate M365 Copilot BizChat grounding.
