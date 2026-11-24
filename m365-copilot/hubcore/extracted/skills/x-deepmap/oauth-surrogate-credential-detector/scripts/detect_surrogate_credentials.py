#!/usr/bin/env python3
import argparse, hashlib, json, math, re

SECRET_KEYS = re.compile(r"(client_?secret|secret(value)?|access_?token|refresh_?token|authorization_?code|private_?key|password|passwd|session_?cookie|cookie|client_?assertion|saml_?assertion|connection_?string)$", re.I)
ID_KEYS = re.compile(r"(tenantId|appId|clientId|objectId|applicationObjectId|servicePrincipalId|environmentId|connectionReferenceId|mcpRegistrationId|registrationId)$", re.I)
JWT = re.compile(r"^eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$")
BEARER = re.compile(r"^Bearer\s+\S+$", re.I)
PEM = re.compile(r"-----BEGIN (?:RSA |EC |ENCRYPTED )?PRIVATE KEY-----")
PLACEHOLDER = re.compile(r"^(?:<[^>]+>|\$\{[^}]+\}|REDACTED|\[REDACTED[^]]*\]|null|none|)$", re.I)

def fp(v): return hashlib.sha256(str(v).encode()).hexdigest()[:8]
def add(findings, rule, path, severity, category, msg, value=None):
    findings.append({"rule":rule,"path":path,"severity":severity,"category":category,"message":msg,"value":"[REDACTED]" if value is not None else None,"fingerprint":fp(value) if value is not None else None})
def walk(obj, path="$", findings=None, tenants=None):
    findings = findings if findings is not None else []
    tenants = tenants if tenants is not None else set()
    if isinstance(obj, dict):
        # R1
        for k,v in obj.items():
            p=f"{path}.{k}"
            if isinstance(v,str) and v and not PLACEHOLDER.match(v):
                if SECRET_KEYS.search(k) or JWT.match(v) or BEARER.match(v) or PEM.search(v):
                    add(findings,"R1",p,"critical","credential-bearing","Secret-like or token-shaped value is present.",v)
            if k.lower()=="tenantid" and isinstance(v,str) and v: tenants.add(v)
        # R2
        state=str(obj.get("state",obj.get("status",""))).lower()
        verified = state=="verified" or obj.get("verified") is True
        evidence=obj.get("authoritativeEvidence",obj.get("evidence",[]))
        if verified and not evidence: add(findings,"R2",path,"high","evidence-invalid","Value is represented as verified without authoritative evidence.")
        # R3
        for k,v in obj.items():
            if ID_KEYS.search(k) and isinstance(v,str) and v.startswith("pres-"):
                add(findings,"R3",f"{path}.{k}","high","evidence-invalid","Presentation ID is used as a tenant object ID.")
        # R4
        consent=str(obj.get("consentState",obj.get("consent",""))).lower()
        if consent in ("granted","approved","adminconsented","admin-consented") and not (obj.get("grantId") or obj.get("assignmentId") or evidence):
            add(findings,"R4",path,"high","evidence-invalid","Consent is shown as granted without authoritative grant evidence.")
        # R5
        if obj.get("mcpUrl") or obj.get("canonicalUrl"):
            if obj.get("inferred") is True or (verified and not obj.get("registryEvidence") and not evidence):
                add(findings,"R5",path,"high","evidence-invalid","MCP endpoint is inferred or lacks registry evidence.")
        # R6
        if obj.get("kind") in ("OAuthGrantPresentation","DelegatedGrant") or "delegatedScopes" in obj:
            if not (obj.get("clientServicePrincipalId") or obj.get("clientId")) or not (obj.get("resourceServicePrincipalId") or obj.get("resourceId")) or not (obj.get("scopes") or obj.get("delegatedScopes")) or not obj.get("consentType"):
                add(findings,"R6",path,"high","blocked","Delegated scopes lack a complete client/resource/consent relationship.")
        # R7
        if obj.get("kind") in ("AppRolePresentation","AppRoleAssignment") or "appRoleId" in obj:
            if not (obj.get("resourceServicePrincipalId") or obj.get("resourceId")) or not obj.get("appRoleId") or not (obj.get("appRoleValue") or obj.get("resolvedRoleValue")):
                add(findings,"R7",path,"high","blocked","Application role is not resolved to a resource service principal and role value.")
        # R9
        health=str(obj.get("health","")).lower()
        if health=="healthy":
            checks=obj.get("healthEvidence",{})
            if not all(checks.get(x) is True for x in ("initialize","toolsList","smokeTest")):
                add(findings,"R9",path,"high","health-unsubstantiated","Healthy status lacks initialize, tools/list, and smoke-test evidence.")
        for k,v in obj.items(): walk(v,f"{path}.{k}",findings,tenants)
    elif isinstance(obj,list):
        for i,v in enumerate(obj): walk(v,f"{path}[{i}]",findings,tenants)
    return findings,tenants

def main():
    ap=argparse.ArgumentParser(); ap.add_argument("input"); ap.add_argument("-o","--output",required=True); a=ap.parse_args()
    raw=open(a.input,"rb").read(); data=json.loads(raw)
    findings,tenants=walk(data)
    if len(tenants)>1: add(findings,"R8","$","critical","cross-tenant-unsafe","Multiple tenant IDs are merged in one authorization artifact.")
    credential=any(f["category"]=="credential-bearing" for f in findings)
    critical=any(f["severity"]=="critical" for f in findings)
    classification="credential-bearing" if credential else "cross-tenant-unsafe" if any(f["rule"]=="R8" for f in findings) else "blocked" if findings else "metadata-only-safe"
    report={"sha256":hashlib.sha256(raw).hexdigest(),"classification":classification,"disposition":"quarantine" if critical else "block-provisioning" if findings else "allow-metadata-use","safeToProvision":not findings,"safeToStore":not credential,"safeToShare":not credential,"findings":findings,"tenantIdsObserved":sorted(tenants)}
    with open(a.output,"w",encoding="utf-8") as f: json.dump(report,f,indent=2); f.write("\n")
if __name__=="__main__": main()
