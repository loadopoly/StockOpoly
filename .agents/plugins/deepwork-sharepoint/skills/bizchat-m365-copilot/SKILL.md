---
name: bizchat-m365-copilot
description: >-
  Unifies Microsoft 365 Copilot BizChat / Work IQ with DeepWork SharePoint MCP,
  Desktop Commander MCP, and Autonomous Tool Forging. Use when coordinating
  cloud M365 Copilot accumulation, declarative agent manifests, or round-trip
  BizChat-to-workstation-to-SharePoint handoff workflows.
---

# BizChat & M365 Copilot Integration Expert

Connects **Microsoft 365 Copilot (BizChat / Work IQ)**, **SharePoint MCP**, **Desktop Commander MCP**, and **DeepWork Tool-Forge** into one closed-loop agentic workflow.

## Unified 4-Stage Closed Loop

1. **Cloud Discovery & Staging (BizChat / Work IQ + SharePoint MCP)**:
   - BizChat / Work IQ searches across SharePoint sites (`fm-ops-dcops`, `hds-cto-pcoeh`, `hds-cto-pte`, `hds-sales-seps`), Teams, Outlook, and personal OneDrive.
   - Stages source documents without modifying originals via `Upload from URL` (`sourceUrl`, `destinationDocumentLibraryId`, `destinationFolderId`) → verbatim `operationToken` → `CheckOperationStatus` into:
     - **Library**: `b!koCaBBlJnUKxad1-bJ8sN1DU8FayxqxKhwQBSzNxasdtOoBUZnZETbU1u_mqmvQu`
     - **Folder**: `Analyst Lead Handoff Artifacts` (`013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ`)
2. **Local Deep Work & Search (Desktop Commander MCP)**:
   - Uses `list_directory`, `start_search`, `read_file`, `edit_block`, and `start_process` across the synced OneDrive/SharePoint handoff folder and `DeepWork/` workspace to perform deep multi-file extraction, cross-referencing, and code/script automation.
3. **Autonomous Tool Forging (Data Archaeologist + Tool-Forge + Verifier)**:
   - Profiles staged `.xlsx`, `.pptx`, `.docx`, and `.pdf` files with `moe_profile_data`.
   - Synthesizes deterministic, reusable MCP tools with `moe_forge_tool` (hot-loaded immediately and verified by `verifier-governor`).
4. **BizChat-Ready Grounding Publish (SharePoint MCP → BizChat)**:
   - Writes structured Markdown / JSON executive handoff artifacts back into `Analyst Lead Handoff Artifacts` via `sp_write_artifact`.
   - Because OneDrive/SharePoint syncs automatically, **M365 Copilot BizChat** (in Teams, Web, Word, PowerPoint, and Outlook) can immediately cite and reason over those DeepWork outputs.

## M365 Copilot Declarative Agent Manifests (BizChat Native)

Located in [m365-copilot/](../../../../m365-copilot/) for packaging with **Microsoft 365 Agents Toolkit** or **Copilot Studio**:
- [m365-copilot/manifest.json](../../../../m365-copilot/manifest.json) — M365 App Manifest (`copilotAgents.declarativeAgents`).
- [m365-copilot/declarativeAgent.json](../../../../m365-copilot/declarativeAgent.json) — BizChat Declarative Agent grounded on `OneDriveAndSharePoint` (scoped to all 5 HDS SharePoint/OneDrive URLs + `Analyst Lead Handoff Artifacts`) and wired to `ai-plugin.json`.
- [m365-copilot/ai-plugin.json](../../../../m365-copilot/ai-plugin.json) — v2.4 `RemoteMCPServer` plugin manifest bridging BizChat directly to DeepWork's MCP tools when exposed via HTTPS tunnel / Azure Container Apps / Dev Tunnels.

## Reusable BizChat / Work IQ Handoff Prompt Template

Copy into **M365 Copilot BizChat (Work IQ)** when accumulating new source files for DeepWork:

```text
Using SharePoint MCP tools for DeepWork, find all recent files related to <TOPIC> across
fm-ops-dcops, hds-cto-pcoeh, hds-cto-pte, and hds-sales-seps.
Copy each relevant file (without modifying originals) into:
- destinationDocumentLibraryId: b!koCaBBlJnUKxad1-bJ8sN1DU8FayxqxKhwQBSzNxasdtOoBUZnZETbU1u_mqmvQu
- destinationFolderId: 013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ
Verify each async copy with CheckOperationStatus using the exact verbatim operationToken,
then list all copied filenames and sourceUrls so DeepWork can profile them and forge tools.
```
