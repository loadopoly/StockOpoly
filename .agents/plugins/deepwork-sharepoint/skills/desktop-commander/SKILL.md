---
name: desktop-commander
description: >-
  Executes guarded local workstation operations via Desktop Commander MCP
  (filesystem reads/writes, surgical edit_block diffs, recursive file/content search,
  and shell/process automation). Use when DeepWork or BizChat workflows require
  local data processing, code edits, or workstation tool execution.
---

# Desktop Commander MCP Expert

Provides local workstation execution for DeepWork and bridges M365 Copilot / BizChat cloud workflows with local deep-work pipelines.

## Active MCP Configuration

Mounted in [.agents/plugins/deepwork-sharepoint/mcp_config.json](../../mcp_config.json) under `"desktop-commander"` backed by [mcp/desktop_commander_mcp.ps1](../../../../mcp/desktop_commander_mcp.ps1) (zero-dependency Windows PowerShell implementation matching the official `@wonderwhy-er/desktop-commander` tool contract).

- **Policy config**: [config/desktop_commander.json](../../../../config/desktop_commander.json)
- **Official npx / Docker upgrade template**: [config/desktop_commander_official.example.json](../../../../config/desktop_commander_official.example.json)

## Core Tools & Best Practices

1. **Inspect & Configure Guardrails**:
   - Call `get_config` first to verify `allowedDirectories` and `blockedCommands`.
   - Call `set_config_value` only with explicit user confirmation when expanding `allowedDirectories`.
2. **Search & Inspect Local Synced SharePoint Data**:
   - Call `list_directory` or `start_search` (`searchType: "files"` or `"content"`) across:
     - `C:\Users\9004530\OneDrive - HD Supply, Inc\Documents\Copilot\Analyst Lead Handoff Artifacts`
     - `C:\Users\9004530\OneDrive - HD Supply, Inc\Documents\Antigravity\GitHub\DeepWork`
     - `C:\Users\9004530\HD Supply, Inc\EPMO - VAS Initiatives - Documents`
   - Call `get_file_info` before reading large files; use `read_file` with `offset` and `length` for bounded reads.
3. **Surgical Edits & Generation**:
   - Prefer `edit_block` (exact `old_string` → `new_string` replacement) over full-file `write_file` rewrites to avoid clobbering existing content.
4. **Guarded Process & Script Execution**:
   - Use `start_process` (with explicit `cwd` and `timeout_ms`) to run verification suites, forged tools, or data transformation scripts.
   - Use `list_processes` to inspect workstation diagnostics (e.g., checking running IDE/OneDrive sync processes).

## Handoff to BizChat & SharePoint

Whenever Desktop Commander produces a refined report, dataset, or executive handoff artifact locally:
1. Verify outputs cleanly.
2. Hand off to `sharepoint-connector` (`sp_write_artifact`) to publish into `Analyst Lead Handoff Artifacts` (`destinationFolderId: 013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ`) so M365 Copilot BizChat immediately grounds on the updated artifact.
