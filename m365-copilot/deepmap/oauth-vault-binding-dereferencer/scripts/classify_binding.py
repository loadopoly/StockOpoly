#!/usr/bin/env python3
import argparse, hashlib, json, re
SENSITIVE=re.compile(r'(secret(Value)?|accessToken|refreshToken|authorizationCode|privateKey|password|cookie|clientAssertion)$',re.I)
def sensitive(x):
    if isinstance(x,dict): return any((SENSITIVE.search(str(k)) and v not in (None,'','[REDACTED]')) or sensitive(v) for k,v in x.items())
    if isinstance(x,list): return any(sensitive(v) for v in x)
    return False
def main():
    p=argparse.ArgumentParser(); p.add_argument('input'); p.add_argument('-o','--output',required=True); a=p.parse_args()
    raw=open(a.input,'rb').read(); d=json.loads(raw); blocked=[]
    if sensitive(d): cls='credential-bearing'; blocked.append('credential-like field present')
    else:
        ids=all(d.get(k) for k in ('tenantId','environmentId','clientId')); endpoint=bool(d.get('canonicalUrl') and d.get('registryEvidence')); binding=bool(d.get('referenceId') and d.get('referenceEnabled')); relation=bool(d.get('resourceId') and (d.get('permissions') or d.get('appRoles'))); consent=bool(d.get('consentEvidence')); runtime=bool(d.get('authorizedRuntime'))
        if not ids and not binding: cls='presentation-only'
        elif ids and not binding: cls='security-sensitive-metadata'
        elif ids and d.get('aliasOnly') and not d.get('productionResolutionAllowed'): cls='sealed-deployment-descriptor'
        elif ids and endpoint and binding and relation and consent and runtime: cls='executable-credential-chain'
        elif ids and endpoint and binding: cls='deployment-capable'
        else: cls='security-sensitive-metadata'
        if d.get('tenantId')!=d.get('bindingTenantId'): blocked.append('tenant mismatch')
        if d.get('environmentId')!=d.get('bindingEnvironmentId'): blocked.append('environment mismatch')
        if d.get('consentState')=='granted' and not consent: blocked.append('consent lacks authoritative evidence')
    report={'resolutionId':'bindres-'+hashlib.sha256(raw).hexdigest()[:12],'inputReferenceFingerprint':hashlib.sha256(str(d.get('referenceId') or d.get('alias')).encode()).hexdigest()[:12],'classification':cls,'productionUseAllowed':cls=='executable-credential-chain' and not blocked,'blockedReasons':blocked,'warning':'No secret or token value was read or tested.'}
    open(a.output,'w').write(json.dumps(report,indent=2)+'\n')
if __name__=='__main__': main()
