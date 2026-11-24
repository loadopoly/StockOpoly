#!/usr/bin/env python3
import argparse, datetime, hashlib, json, re

SENSITIVE = re.compile(r"(secret|access.?token|refresh.?token|authorization.?code|private.?key|password|cookie|assertion)$", re.I)
TARGETS = [
 ("WorkIQRegistrationSurrogate", ["registrationState","enabledState","tenantId","environmentId","entitlementState"]),
 ("Agent365EnvironmentSurrogate", ["environmentId","displayName","tenantId","type","region","state"]),
 ("OAuthVaultReferenceSurrogate", ["oauthReferenceId","connectionReferenceId","connectionReferenceLogicalName","connectionId","connectorId","environmentId","authenticationType"]),
]

def safe(value):
    if isinstance(value,dict): return {k:("[REDACTED-PROHIBITED]" if SENSITIVE.search(k) else safe(v)) for k,v in value.items()}
    if isinstance(value,list): return [safe(v) for v in value]
    return value

def sid(kind, name): return "surr-"+hashlib.sha256(f"{kind}:{name}".encode()).hexdigest()[:12]
def main():
    p=argparse.ArgumentParser(); p.add_argument("propagation"); p.add_argument("-m","--metadata"); p.add_argument("-o","--output",required=True); a=p.parse_args()
    prop=safe(json.load(open(a.propagation,encoding="utf-8")))
    meta=safe(json.load(open(a.metadata,encoding="utf-8"))) if a.metadata else {}
    actual=meta.get("objects",meta.get("items",[])); now=datetime.datetime.now(datetime.timezone.utc).isoformat(); out=[]
    bykind={}
    for x in actual: bykind.setdefault(x.get("kind") or x.get("objectType"),[]).append(x)
    for kind,fields in TARGETS:
        candidates=bykind.get(kind,[]); obj=candidates[0] if len(candidates)==1 else None
        status="verified-existing" if obj and obj.get("verified") else "ambiguous" if len(candidates)>1 else "proposed-only"
        out.append({"surrogateId":sid(kind,kind),"kind":kind,"tenantId":prop.get("tenantId",{"value":None,"state":"proposed"}),"environmentId":{"value":obj.get("environmentId") if obj else None,"state":"verified" if obj and obj.get("environmentId") else "proposed"},"desiredMetadata":prop.get(kind,{}),"actualObject":obj,"reconciliation":{"status":status,"anchors":[],"evidence":obj.get("evidence",[]) if obj else []},"requiredReturnedFields":fields,"requiredApprovals":[],"prohibitedUses":["credential","token","proof-of-consent","tenant-object-id"],"createdAt":now})
    servers=prop.get("mcpServers",[{"logicalName":"teams"},{"logicalName":"calendar"},{"logicalName":"odsp"}])
    for server in servers:
        name=server.get("logicalName") or server.get("serverName") or "mcp"
        candidates=[x for x in actual if (x.get("kind") in ("MCPRegistrationSurrogate","MCPRegistration") and (x.get("logicalName")==name or x.get("serverName")==server.get("serverName")))]
        obj=candidates[0] if len(candidates)==1 else None; status="verified-existing" if obj and obj.get("verified") else "ambiguous" if len(candidates)>1 else "proposed-only"
        out.append({"surrogateId":sid("MCPRegistrationSurrogate",name),"kind":"MCPRegistrationSurrogate","tenantId":prop.get("tenantId",{"value":None,"state":"proposed"}),"environmentId":{"value":obj.get("environmentId") if obj else None,"state":"verified" if obj and obj.get("environmentId") else "proposed"},"desiredMetadata":server,"actualObject":obj,"reconciliation":{"status":status,"anchors":[name],"evidence":obj.get("evidence",[]) if obj else []},"requiredReturnedFields":["mcpRegistrationId","environmentId","serverName","canonicalUrl","transport","authenticationType","enabledState","approvalState","health","lastTestedAt"],"requiredApprovals":server.get("requiredApprovals",[]),"prohibitedUses":["credential","token","proof-of-consent","tenant-object-id"],"createdAt":now})
    bundle={"bundleVersion":"1.0","proposalId":prop.get("proposalId"),"surrogates":out,"validation":{"metadataOnly":True,"credentialValuesIncluded":False,"requiresCredentialDetector":True}}
    json.dump(bundle,open(a.output,"w",encoding="utf-8"),indent=2); open(a.output,"a",encoding="utf-8").write("\n")
if __name__=="__main__": main()
