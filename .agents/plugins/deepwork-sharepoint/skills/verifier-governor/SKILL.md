---
name: verifier-governor
description: >-
  Verifies autonomously forged tools, enforces SharePoint write governance, checks
  audit logs, and runs end-to-end smoke tests. Use after forging a tool or before
  publishing artifacts to SharePoint.
---

# Verifier & Governor Expert

Acts as the quality and safety gate for the DeepWork MoE system.

## Verification Checklist

1. **Forged Tool Smoke Test**:
   - Call `moe_list_forged_tools` and confirm the forged tool appears with `"verified": true`.
   - Invoke the forged tool directly via MCP and verify:
     - `isError` is `false`
     - Output is valid, non-empty JSON matching the expected schema
     - No unintended side effects occurred
2. **Governance & Audit Check**:
   - Confirm `logs/agentic_audit.jsonl` recorded the `PreToolUse` / `PostToolUse` and MCP server events.
   - Confirm no write targeted an unregistered `documentLibraryId` without user approval.
3. **End-to-End Harness**:
   - Run the verification script:
     `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify_deepwork.ps1`
   - Ensure all assertions (MCP handshake, SharePoint connection lookup, pre-forged tool call, dynamic tool forge + live execution, and hook guard decision checks) pass with exit code `0`.
