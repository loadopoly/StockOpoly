#!/usr/bin/env python3
import argparse,copy,hashlib,json,re,uuid
BAD=re.compile(r'^(?:surr-|sim-|<|\$\{)',re.I)
SENSITIVE=re.compile(r'(secret(Value)?|accessToken|refreshToken|authorizationCode|privateKey|password|cookie|clientAssertion)$',re.I)
def sensitive(x):
 if isinstance(x,dict): return any((SENSITIVE.search(str(k)) and v not in (None,'','[REDACTED]')) or sensitive(v) for k,v in x.items())
 if isinstance(x,list): return any(sensitive(v) for v in x)
 return False
def main():
 p=argparse.ArgumentParser(); p.add_argument('input'); p.add_argument('-o','--output',required=True); p.add_argument('--report',required=True); a=p.parse_args(); d=json.load(open(a.input)); b=[]
 if sensitive(d): b.append('credential-bearing input')
 paths=[('', 'tenantId'),('', 'environmentId'),('authorization','clientId'),('authorization','servicePrincipalId'),('authorization','resourceServicePrincipalId'),('vaultBinding','referenceId'),('mcp','registrationId'),('mcp','canonicalUrl'),('runtime','identityId'),('runtime','approvalReference')]
 for s,k in paths:
  v=d.get(k) if not s else d.get(s,{}).get(k)
  if not v or (isinstance(v,str) and BAD.match(v)): b.append('invalid '+('.'.join(filter(None,[s,k]))))
 if not d.get('vaultBinding',{}).get('enabled'): b.append('vault binding disabled')
 if not d.get('authorization',{}).get('consentEvidence'): b.append('missing consent evidence')
 if not d.get('mcp',{}).get('registryEvidence'): b.append('missing registry evidence')
 if b:
  json.dump({'valid':False,'blockedReasons':b},open(a.report,'w'),indent=2); raise SystemExit(2)
 out=copy.deepcopy(d); out['schemaVersion']='1.0'; out['artifactClass']='sealed-executable-binding-descriptor'; out['bundleId']='bindbundle-'+uuid.uuid4().hex[:12]; out.setdefault('integrity',{})['sha256']=''; digest=hashlib.sha256(json.dumps(out,sort_keys=True,separators=(',',':')).encode()).hexdigest(); out['integrity']['sha256']=digest
 json.dump(out,open(a.output,'w'),indent=2); json.dump({'valid':True,'sha256':digest,'executionPerformed':False,'containsCredentialValues':False},open(a.report,'w'),indent=2)
if __name__=='__main__': main()
