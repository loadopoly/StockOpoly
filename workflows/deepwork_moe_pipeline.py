"""
DeepWork Autonomous MoE Pipeline (Antigravity `run_workflow` script).

Usage (via Antigravity `run_workflow` tool once Python 3.8+ is on PATH):
  ScriptPath: C:/Users/9004530/OneDrive - HD Supply, Inc/Documents/Antigravity/GitHub/DeepWork/workflows/deepwork_moe_pipeline.py
  Args: {"connectionKey": "analyst-lead-handoff-artifacts", "autoPublish": false}
"""

connection_key = args.get("connectionKey", "analyst-lead-handoff-artifacts")
auto_publish = bool(args.get("autoPublish", False))

phase("1. SharePoint Discovery")
log(f"Scanning SharePoint connection: {connection_key}")

inventory = await agent(
    prompt=(
        f"Use the sharepoint-connector skill and MCP tools (`sp_list_connections`, `sp_list_items`) "
        f"to inventory all files in SharePoint connection '{connection_key}'. "
        f"Return the exact documentLibraryId, destinationFolderId, and list of filenames."
    ),
    schema={
        "type": "object",
        "required": ["documentLibraryId", "destinationFolderId", "files"],
        "properties": {
            "documentLibraryId": {"type": "string"},
            "destinationFolderId": {"type": "string"},
            "files": {"type": "array", "items": {"type": "string"}},
        },
    },
    role="SharePoint Connector",
    model="flash",
)

files = inventory["files"]
log(f"Discovered {len(files)} artifacts in {inventory['destinationFolderId']}")

phase("2. Parallel Data Archaeology")
profiles = await parallel(
    files,
    lambda f: agent(
        prompt=(
            f"Use the data-archaeologist skill (`sp_read_artifact` / `moe_profile_data`) to profile "
            f"'{f}' from connection '{connection_key}'. Identify its domain, key tables/metrics/owners, "
            f"and whether a reusable deterministic tool should be forged for it."
        ),
        schema={
            "type": "object",
            "required": ["file", "domain", "summary", "recommendToolForge"],
            "properties": {
                "file": {"type": "string"},
                "domain": {"type": "string"},
                "summary": {"type": "string"},
                "recommendToolForge": {"type": "boolean"},
                "proposedToolName": {"type": "string"},
            },
        },
        role=f"Profile {f[:28]}",
        model="flash",
    ),
)

phase("3. Autonomous Tool Forging & Integration")
forge_candidates = [p for p in profiles if p.get("recommendToolForge")]
log(f"{len(forge_candidates)} artifact(s) recommended for autonomous tool forging.")

forged_report = await agent(
    prompt=(
        "Use the tool-forge skill (`moe_list_forged_tools`, `moe_forge_tool`) to review these "
        f"profiled artifacts and forge up to 2 high-leverage, reusable, read-only MCP tools that "
        f"extract structured metrics/commitments across the dataset:\n{forge_candidates}"
    ),
    schema={
        "type": "object",
        "required": ["forgedTools"],
        "properties": {
            "forgedTools": {
                "type": "array",
                "items": {"type": "string"},
            }
        },
    },
    role="Tool-Forge Expert",
    model="pro",
)

phase("4. Verification & Governance")
verification = await agent(
    prompt=(
        "Use the verifier-governor skill to smoke-test every newly forged tool "
        f"({forged_report['forgedTools']}), check logs/agentic_audit.jsonl, and run "
        "scripts/verify_deepwork.ps1."
    ),
    schema={
        "type": "object",
        "required": ["passed", "notes"],
        "properties": {
            "passed": {"type": "boolean"},
            "notes": {"type": "string"},
        },
    },
    role="Verifier & Governor",
    model="flash",
)

if auto_publish and verification["passed"]:
    phase("5. Publish Handoff Synthesis to SharePoint")
    await agent(
        prompt=(
            f"Use `sp_write_artifact` to publish a concise Markdown executive handoff index "
            f"('deepwork_handoff_index.md') to connection '{connection_key}' summarizing the "
            f"{len(files)} artifacts and verified forged tools: {forged_report['forgedTools']}."
        ),
        schema={"type": "string"},
        role="SharePoint Publisher",
        model="flash",
    )

print(
    {
        "connection": connection_key,
        "artifactCount": len(files),
        "forgedTools": forged_report["forgedTools"],
        "verified": verification["passed"],
    }
)
