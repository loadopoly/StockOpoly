---
name: sharepoint-connector
description: >-
  Operates the DeepWork SharePoint MCP server using canonical Work IQ / Microsoft Graph
  identifiers (documentLibraryId, parentFolderId, destinationFolderId, folderName,
  sourceUrl, operationToken). Use when accumulating, listing, reading, or publishing
  artifacts across SharePoint sites and OneDrive.
---

# SharePoint Connector Expert

Manages cross-site SharePoint & OneDrive artifact accumulation and handoff publication through `deepwork-sharepoint-moe` (schema-compatible with Microsoft Work IQ SharePoint MCP for DeepWork).

## Canonical Destination Connections

Defined in [config/sharepoint_connections.json](../../../../config/sharepoint_connections.json):

```json
{
  "analyst-lead-handoff-artifacts": {
    "folderName": "Analyst Lead Handoff Artifacts",
    "documentLibraryId": "b!koCaBBlJnUKxad1-bJ8sN1DU8FayxqxKhwQBSzNxasdtOoBUZnZETbU1u_mqmvQu",
    "parentFolderId": "013SXOB3AJ4IBZNIUMSNFYS7KKJ4QYJ724",
    "destinationFolderId": "013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ"
  },
  "analyst-lead-handoff-erp": {
    "folderName": "ERP",
    "documentLibraryId": "b!koCaBBlJnUKxad1-bJ8sN1DU8FayxqxKhwQBSzNxasdtOoBUZnZETbU1u_mqmvQu",
    "parentFolderId": "013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ",
    "destinationFolderId": "013SXOB3CMC67EF26FDBH34L7YEXSUSNAN"
  }
}
```

## Registered Upstream Accumulation Domains (6 Sites / 24 Example Artifacts)

- `https://hdsupplyinc.sharepoint.com/sites/fm-ops-dcops` — DC Ops, STO Optimization, Morning Ops Roadmap, Central Ops, Strategic Portfolio, FastBreak ERP-to-SAP Process Map
- `https://hdsupplyinc.sharepoint.com/sites/hds-cto-pcoeh` — Quarterly Planning Excel inputs/readouts, Q4 2026 / Q1 2027 Commitments & Dependencies, Supply Chain SLA PDFs, Product Roles Operating Model & Quarterly Plan-to-Delivery Role Guide
- `https://hdsupplyinc.sharepoint.com/teams/hds-cto-pte` — Commercial Channel / Sales Readiness / Wave 5 Supply Chain & Fulfillment
- `https://hdsupplyinc.sharepoint.com/teams/hds-sales-seps` — Executive Supply Chain briefings
- `https://hdsupplyinc-my.sharepoint.com/personal/nicole_wilson_hdsupply_com` — Supply Chain HR Org Charts
- `https://hdsupplyinc.sharepoint.com/teams/hds-infosec-sapsec` — S/4HANA Role Optimization, SailPoint–SAP GRC integration, TMS–GRC integration, SCM Design, ECC/S4/MDG/Fiori/EWM Roles Project Plan

## Standard Operations

1. **Inspect active transport & connections**: Call `sp_list_connections`.
2. **Browse accumulated artifacts**: Call `sp_list_items` with `connectionKey: "analyst-lead-handoff-artifacts"`.
3. **Create a folder**: Call `sp_create_folder` with `folderName`, `documentLibraryId`, and `parentFolderId`.
4. **Copy/Accumulate from a SharePoint or OneDrive URL (Async)**:
   - Call `sp_upload_from_url` with `sourceUrl`, `destinationDocumentLibraryId`, `destinationFolderId`, and optional `filename`.
   - Originals at `sourceUrl` are never modified.
   - Poll `sp_check_operation_status` with the returned `operationToken` **character-for-character verbatim** (zero modification, truncation, or reformatting).
5. **Read artifacts**: Call `sp_read_artifact` on `.xlsx`, `.pptx`, `.docx`, `.pdf`, `.csv`, `.json`, or `.md`.
6. **Publish handoff summaries**: Call `sp_write_artifact` with `fileName` and UTF-8 `content`.

## Switching Transport Modes

- **Local Sync Bridge (Active immediately, zero config)**: Uses the synced OneDrive/SharePoint folder (`C:\Users\9004530\OneDrive - HD Supply, Inc\Documents\Copilot\Analyst Lead Handoff Artifacts`).
- **Direct Microsoft Graph API**: Set `SHAREPOINT_ACCESS_TOKEN` in `mcp_config.json` env.
- **Work IQ / Agent 365 Remote SharePoint MCP**: Copy [config/remote_sharepoint_mcp.example.json](../../../../config/remote_sharepoint_mcp.example.json) into `mcp_config.json`.
