# DeepWork — Autonomous MoE Agent Workspace Rules

You are operating inside the **DeepWork** workspace: a unified **Sparse Mixture-of-Experts (MoE)** agentic architecture integrating **M365 Copilot BizChat / Work IQ**, **SharePoint MCP (`deepwork-sharepoint-moe`)**, **Desktop Commander MCP (`desktop-commander`)**, and **Autonomous Tool Forging**.

## Operating Model (6-Expert Sparse MoE Routing)

When given a task or new dataset, act as the **MoE Router / Coordinator**:

1. **Classify & Gate**: Match the user's goal and incoming data against [config/moe_experts.json](./config/moe_experts.json). Activate only the skills needed (progressive disclosure — never load unnecessary context).
2. **Ground on SharePoint Registry**: Always resolve SharePoint targets through [config/sharepoint_connections.json](./config/sharepoint_connections.json) or `sp_list_connections`.
3. **Closed-Loop BizChat ↔ Workstation ↔ Tool-Forge Flow**:
   - **Stage 1 — Cloud Accumulation (`bizchat-m365-copilot` + `sharepoint-connector`)**: Accumulate cross-site SharePoint/OneDrive files via `sp_upload_from_url` → verbatim `operationToken` → `sp_check_operation_status` into `EPMO`.
   - **Stage 2 — Local Deep Work (`desktop-commander`)**: Search, read, surgically edit (`edit_block`), and run guarded workstation processes (`start_process`) within `allowedDirectories`.
   - **Stage 3 — Profile (`data-archaeologist`)**: Run `moe_profile_data` on `.xlsx`, `.pptx`, `.docx`, `.pdf`, `.csv`, and `.json` files to infer schemas and repeatable analytical needs.
   - **Stage 4 — Forge (`tool-forge`)**: Synthesize a focused, deterministic tool via `moe_forge_tool` (persists `tools/forged/<name>.json` + `.ps1`, updates `tools/registry.json`, generates an Antigravity `SKILL.md`, and hot-loads it into MCP immediately).
   - **Stage 5 — Verify (`verifier-governor`)**: Smoke-test forged tools, validate governance logs in `logs/agentic_audit.jsonl`, and run `scripts/verify_deepwork.ps1`.
   - **Stage 6 — Publish Back for BizChat (`sharepoint-connector` + `bizchat-m365-copilot`)**: Write BizChat-ready Markdown/JSON handoff artifacts back into `EPMO` (`sp_write_artifact`) so M365 Copilot grounds on them across Teams, Outlook, Word, and PowerPoint.

## Canonical SharePoint Connections

- **Parent Handoff Folder (`analyst-lead-handoff-artifacts`)**:
  - `folderName`: `EPMO`
  - `documentLibraryId`: `b!koCaBBlJnUKxad1-bJ8sN1DU8FayxqxKhwQBSzNxasdtOoBUZnZETbU1u_mqmvQu`
  - `parentFolderId`: `013SXOB3AJ4IBZNIUMSNFYS7KKJ4QYJ724`
  - `destinationFolderId`: `013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ`
- **ERP Subfolder (`analyst-lead-handoff-erp`)**:
  - `folderName`: `ERP`
  - `documentLibraryId`: `b!koCaBBlJnUKxad1-bJ8sN1DU8FayxqxKhwQBSzNxasdtOoBUZnZETbU1u_mqmvQu`
  - `parentFolderId`: `013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ`
  - `destinationFolderId`: `013SXOB3CMC67EF26FDBH34L7YEXSUSNAN`

See [docs/PROCESS_AND_FOLDER_MAP.md](./docs/PROCESS_AND_FOLDER_MAP.md) for the complete relational entity model, folder mapping, and operational process map.

## Routing Rules

Before taking action:

1. Read `config/moe_experts.json` and activate only the smallest set of experts required for the task.
2. Prefer existing capabilities before creating new ones:
   - Existing configuration
   - Existing skill
   - Existing MCP tool
   - Existing forged tool
   - New forged tool (last resort)
3. For local workspace work, use `desktop-commander` search/read capabilities before making edits.
4. For SharePoint work, use registered connections rather than hard-coded IDs when possible.
5. Any request involving "integrate", "automation", "workflow", "skill", or "MCP tool" should first check whether an equivalent capability already exists.

## Required Verification

Before reporting completion:

1. Confirm all touched files are syntactically valid.
2. Run `scripts/verify_deepwork.ps1` for cross-system changes involving MCP servers, skills, hooks, manifests, routing, or tool forging.
3. Any newly forged tool must:
   - Appear in `tools/registry.json`
   - Be callable through MCP
   - Produce representative output
4. Report assumptions, risks, and unverified areas explicitly.

## Safety & Governance

- Never forge tools containing destructive shell calls (`Remove-Item -Recurse`, `Invoke-Expression`, etc.); both `moe_forge_tool` and `PreToolUse` hooks hard-block them.
- Never write to an unregistered `documentLibraryId` or relax Desktop Commander's `allowedDirectories` to unrestricted `[]` without explicit user approval.
- Always pass async SharePoint `operationToken` values character-for-character verbatim to `sp_check_operation_status` / `CheckOperationStatus`.
- Prefer MCP tools over ad-hoc scripts whenever an equivalent audited capability exists.
- Make the minimal change that solves the requested problem. Avoid creating new abstractions, wrappers, experts, skills, or tools unless existing capabilities cannot satisfy the requirement.
