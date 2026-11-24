---
name: tool-forge
description: >-
  Autonomously designs, registers, and hot-integrates new reusable MCP tools and
  Antigravity skills from profiled data schemas. Use when the agent needs a new
  deterministic capability to process, validate, or automate recurring data tasks.
---

# Tool-Forge Expert (Autonomous Tool Synthesis)

Enables DeepWork to expand its own toolset at runtime with zero restarts.

## When to Forge a Tool

Forge a tool when incoming data reveals a repeatable analytical, extraction, validation, or reporting task (for example: parsing an Excel action-item log, scoring handoff readiness, or summarizing governance decks).

## Forging Protocol

1. **Check Existing Tools First**:
   - Call `moe_list_forged_tools` to avoid duplicating an existing forged tool.
2. **Design a Clean Contract**:
   - `name`: lowercase `snake_case` (3–49 chars, e.g., `extract_action_items`).
   - `inputSchema`: valid JSON Schema `object` with clear property descriptions and defaults.
   - `scriptBody`: clean, idempotent PowerShell 5.1+ code that reads parameters from `$ToolArgs` (`PSCustomObject`) and returns an `[ordered]@{ ... }` object.
   - **Zero external dependencies**: rely on PowerShell built-ins and .NET (`System.IO.Compression.FileSystem`, `Import-Csv`, `ConvertFrom-Json`, XML DOM).
   - **Read-only by default**: return structured data; leave SharePoint writes to `sp_write_artifact`.
3. **Call `moe_forge_tool`**:
   - Automatically performs safety pattern checks, PowerShell AST syntax parsing, persists `tools/forged/<name>.json` + `tools/forged/<name>.ps1`, updates `tools/registry.json`, generates `.agents/plugins/deepwork-sharepoint/skills/forged-<name>/SKILL.md`, and **hot-loads** the tool into `tools/list` & `tools/call`.
4. **Hand Off to `verifier-governor`**:
   - Immediately test the forged tool by calling it via MCP with representative arguments and verifying its JSON output.
