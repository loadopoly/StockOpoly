# DeepWork — SharePoint MCP, Desktop Commander MCP & M365 Copilot BizChat MoE Agent

A zero-dependency, SOTA **6-Expert Sparse Mixture-of-Experts (MoE)** Antigravity workspace, plugin, and **M365 Copilot BizChat** integration uniting:
1. **M365 Copilot BizChat / Work IQ** (cloud discovery, declarative agent manifests, cross-site SharePoint accumulation)
2. **SharePoint MCP (`deepwork-sharepoint-moe`)** (dual-mode Graph API + local sync bridge, async `sp_upload_from_url` / `sp_check_operation_status`, native Office/PDF extraction)
3. **Desktop Commander MCP (`desktop-commander`)** (guarded local workstation filesystem, surgical `edit_block`, recursive search, and shell/process automation)
4. **Autonomous Tool-Forge** (`moe_forge_tool` — profiles real data, synthesizes & AST-validates new MCP tools + Antigravity skills, and hot-loads them at runtime)

## Architecture

```mermaid
flowchart LR
    subgraph Cloud["M365 Copilot BizChat / Work IQ (5 SharePoint & OneDrive Sites)"]
        B1["BizChat Declarative Agent\n(m365-copilot/declarativeAgent.json + ai-plugin.json)"]
        S1["fm-ops-dcops | hds-cto-pcoeh | hds-cto-pte | hds-sales-seps | OneDrive"]
    end

    subgraph Dest["Destination SharePoint Library"]
        D1["EPMO\nLibrary: b!koCaBBlJnUKxad1-..._mqmvQu\nFolderId: 013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ"]
    end

    subgraph MoE["DeepWork 6-Expert Sparse MoE (Antigravity Plugin)"]
        R["MoE Router (AGENTS.md + moe-router)"]
        E0["bizchat-m365-copilot"]
        E1["sharepoint-connector"]
        E2["desktop-commander"]
        E3["data-archaeologist"]
        E4["tool-forge"]
        E5["verifier-governor + hooks.json"]
    end

    subgraph MCPs["Mounted MCP Servers (Stdio)"]
        M1["deepwork-sharepoint-moe\n(SharePoint + Hot-Loaded Forged Tools)"]
        M2["desktop-commander\n(Guarded Local Files, Search & Shell)"]
    end

    S1 -->|"sp_upload_from_url\n(verbatim operationToken -> CheckOperationStatus)"| Dest
    B1 <-->|"RemoteMCPServer / SharePoint Grounding"| Dest
    Dest <--> M1
    R --> E0 & E1 & E2 & E3 & E4 & E5
    E0 & E1 & E3 & E4 <--> M1
    E2 <--> M2
    E4 -->|"moe_forge_tool (AST check + hot reload)"| M1
```

## Canonical SharePoint Connection Example

Registered in [config/sharepoint_connections.json](./config/sharepoint_connections.json):

| Field | Value |
| :--- | :--- |
| **Connection Key** | `analyst-lead-handoff-artifacts` |
| **folderName** | `EPMO` |
| **documentLibraryId** | `b!koCaBBlJnUKxad1-bJ8sN1DU8FayxqxKhwQBSzNxasdtOoBUZnZETbU1u_mqmvQu` |
| **parentFolderId** | `013SXOB3AJ4IBZNIUMSNFYS7KKJ4QYJ724` |
| **destinationFolderId** | `013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ` |
| **Local Sync Bridge** | `C:\Users\9004530\OneDrive - HD Supply, Inc\Documents\Copilot\EPMO` |

## Project Layout

- [AGENTS.md](./AGENTS.md) — Workspace-level 6-expert MoE Coordinator & safety rules.
- [config/sharepoint_connections.json](./config/sharepoint_connections.json) — Destination connection, 5 upstream source domains, and 14 example accumulation manifests.
- [config/desktop_commander.json](./config/desktop_commander.json) — Desktop Commander `allowedDirectories` & `blockedCommands` policy.
- [config/desktop_commander_official.example.json](./config/desktop_commander_official.example.json) — Drop-in switch to official `npx @wonderwhy-er/desktop-commander` or Docker once Node/Docker is installed.
- [config/remote_sharepoint_mcp.example.json](./config/remote_sharepoint_mcp.example.json) — Drop-in Streamable HTTP template for Microsoft Agent 365 / Work IQ remote SharePoint MCP.
- [config/moe_experts.json](./config/moe_experts.json) — Declarative 6-expert routing table.
- [mcp/sharepoint_moe_mcp.ps1](./mcp/sharepoint_moe_mcp.ps1) — Zero-dependency SharePoint + Tool-Forge Stdio MCP server.
- [mcp/desktop_commander_mcp.ps1](./mcp/desktop_commander_mcp.ps1) — Zero-dependency Desktop Commander-compatible Stdio MCP server.
- [m365-copilot/](./m365-copilot/declarativeAgent.json) — Native **M365 Copilot BizChat Declarative Agent** bundle (`manifest.json`, `declarativeAgent.json`, `ai-plugin.json` with `RemoteMCPServer`).
- [.agents/plugins/deepwork-sharepoint/](./.agents/plugins/deepwork-sharepoint/plugin.json) — Native Antigravity plugin (`plugin.json`, `mcp_config.json`, `hooks.json`, `hooks/audit_and_guard.ps1`, `rules/AGENTS.md`, and 7 skills: `moe-router`, `bizchat-m365-copilot`, `sharepoint-connector`, `desktop-commander`, `data-archaeologist`, `tool-forge`, `verifier-governor`).
- [workflows/deepwork_moe_pipeline.py](./workflows/deepwork_moe_pipeline.py) — Antigravity `run_workflow` parallel MoE pipeline.
- [docs/PROCESS_AND_FOLDER_MAP.md](./docs/PROCESS_AND_FOLDER_MAP.md) — Relational Mermaid `erDiagram`, 6-site → 2-folder mapping topology, and end-to-end operational process map.
- [scripts/verify_deepwork.ps1](./scripts/verify_deepwork.ps1) — End-to-end verification suite for both MCP servers, M365 Copilot manifests, autonomous tool forging, and governance hooks.

## Quickstart

1. **Verify everything end-to-end**:
   ```powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify_deepwork.ps1
   ```
2. **Use in Antigravity IDE**: Open `DeepWork/` — Antigravity auto-discovers `.agents/plugins/deepwork-sharepoint/` (both MCP servers, all 7 skills, rules, and hooks).
3. **Connect M365 Copilot BizChat**:
   - **Immediate (Zero Azure Setup)**: Use the BizChat prompt template in [skills/bizchat-m365-copilot/SKILL.md](./.agents/plugins/deepwork-sharepoint/skills/bizchat-m365-copilot/SKILL.md) to accumulate files into `Analyst Lead Handoff Artifacts` (`013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ`) and publish DeepWork handoff summaries back into the same synced SharePoint folder for instant BizChat grounding.
   - **Direct Declarative Agent in BizChat**: Import [m365-copilot/](./m365-copilot/manifest.json) via Microsoft 365 Agents Toolkit, fill `<YOUR_ENTRA_OAUTH_REFERENCE_ID>` and your HTTPS tunnel/host URL in [ai-plugin.json](./m365-copilot/ai-plugin.json).
