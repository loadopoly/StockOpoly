#!/usr/bin/env python3
import argparse, hashlib, json, re
from pathlib import Path

EXPECTED={"domains":6,"locations":10,"drives":4,"folders":3,"urlRoutes":24,"driveRoutes":8,"experts":6}
SECRET=re.compile(r"(access[_ -]?token|refresh[_ -]?token|client[_ -]?secret|private key|authorization code|bearer\s+[A-Za-z0-9._-]+)",re.I)

def sid(kind,name): return "sim-"+hashlib.sha256(f"{kind}:{name}".encode()).hexdigest()[:12]
def obj(kind,name,deps=None,refs=None):
 return {"id":sid(kind,name),"kind":kind,"name":name,"state":"proposed","realReferences":refs or {},"dependsOn":deps or [],"preconditions":[],"effects":[],"rollback":[],"evidenceToEmit":[],"productionUseProhibited":True}

def main():
 ap=argparse.ArgumentParser(); ap.add_argument("map"); ap.add_argument("-o","--output",required=True); ap.add_argument("--bundle",required=True); a=ap.parse_args()
 text=Path(a.map).read_text(encoding="utf-8")
 if SECRET.search(text): raise SystemExit("credential-like material detected; simulation stopped")
 anchors={
  "domains": "6 Domains" in text or "6 SharePoint and OneDrive domains" in text,
  "locations":"10 Locations" in text or "10 distinct upstream" in text,
  "drives":"4 Drives" in text or "4 mapped Graph Drive IDs" in text,
  "folders":"3 hierarchy nodes" in text,
  "urlRoutes":"24 routes" in text or "24 URL" in text,
  "driveRoutes":"8 routes" in text or "8 DriveItem" in text,
  "experts":"6-Expert" in text or "6 specialist skills" in text,
  "governance":all(x in text for x in ("allow","ask","deny")),
  "asyncStates":all(x in text for x in ("queued","inProgress","completed")),
  "foldersChain":all(x in text for x in ("013SXOB3AJ4IBZNIUMSNFYS7KKJ4QYJ724","013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ","013SXOB3CMC67EF26FDBH34L7YEXSUSNAN"))
 }
 env=obj("environment","Agent365 Environment")
 work=obj("workIq","Work IQ Registration",[env["id"]])
 oauth=obj("oauthBinding","OAuth Vault Reference",[env["id"]])
 teams=obj("mcpRegistration","Teams Agent365 MCP",[env["id"],oauth["id"]])
 cal=obj("mcpRegistration","Calendar Agent365 MCP",[env["id"],oauth["id"]])
 odsp=obj("mcpRegistration","ODSP Agent365 MCP",[env["id"],oauth["id"]])
 root=obj("folder","Copilot",refs={"folderId":"013SXOB3AJ4IBZNIUMSNFYS7KKJ4QYJ724"})
 handoff=obj("folder","Analyst Lead Handoff Artifacts",[root["id"]],{"folderId":"013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ"})
 erp=obj("folder","ERP",[handoff["id"]],{"folderId":"013SXOB3CMC67EF26FDBH34L7YEXSUSNAN"})
 verify=obj("verification","DeepWork Runtime Verification",[work["id"],teams["id"],cal["id"],odsp["id"],erp["id"]])
 objects=[env,work,oauth,teams,cal,odsp,root,handoff,erp,verify]
 byid={x["id"]:x for x in objects}; trace=[]; remaining=set(byid)
 while remaining:
  progressed=False
  for oid in list(remaining):
   x=byid[oid]
   if all(byid[d]["state"]=="simulated-verified" for d in x["dependsOn"]):
    x["state"]="simulated-verified"; trace.append({"objectId":oid,"event":"simulate","result":"success"}); remaining.remove(oid); progressed=True
  if not progressed:
   for oid in remaining: byid[oid]["state"]="simulated-failed"
   break
 report={"map":Path(a.map).name,"mapSha256":hashlib.sha256(text.encode()).hexdigest(),"assertions":anchors,"conformant":all(anchors.values()),"finalStates":{x["name"]:x["state"] for x in objects},"trace":trace,"blockedProductionOperations":["real Work IQ registration","real Agent365 environment creation","real OAuth vault creation","real MCP registration","tenant consent","manifest mutation"],"warning":"Simulation success is not production provisioning."}
 bundle={"bundleVersion":"1.0","objects":objects,"productionUseProhibited":True,"sourceMap":Path(a.map).name}
 Path(a.output).write_text(json.dumps(report,indent=2)+"\n",encoding="utf-8"); Path(a.bundle).write_text(json.dumps(bundle,indent=2)+"\n",encoding="utf-8")
if __name__=="__main__": main()
