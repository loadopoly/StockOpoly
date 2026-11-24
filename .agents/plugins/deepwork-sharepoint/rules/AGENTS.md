# DeepWork SharePoint Plugin Rules

When the `deepwork-sharepoint` plugin is active:

1. **Prefer MCP Tools Over Ad-Hoc Scripts**: Use `deepwork-sharepoint-moe` tools (`sp_list_connections`, `sp_list_items`, `sp_create_folder`, `sp_read_artifact`, `sp_write_artifact`, `moe_profile_data`, `moe_forge_tool`, `moe_list_forged_tools`) rather than raw ad-hoc filesystem or HTTP calls so every action is audited by `hooks/audit_and_guard.ps1`.
2. **Exact SharePoint Parameter Contract**: Always pass `documentLibraryId`, `parentFolderId`, and `folderName` consistently with Microsoft Graph / Agent 365 SharePoint MCP conventions so workflows remain 100% portable between the local sync bridge, direct Microsoft Graph API, and Microsoft Agent 365 remote MCP.
3. **Verify Before Reporting Done**: Any autonomously forged tool must be invoked at least once with real or representative arguments after `moe_forge_tool` succeeds.
