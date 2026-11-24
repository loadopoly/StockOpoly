#!/usr/bin/env python3
import argparse,hashlib,json,re,uuid
NS=uuid.UUID('f2f6f1d5-2e9b-5f5d-ae79-b30c8322e8fd'); P=re.compile(r'^(?:surr-|sim-|<YOUR_|\$\{)'); ID=re.compile(r'(tenantId|environmentId|clientId|applicationObjectId|servicePrincipalId|referenceId|registrationId)$',re.I); URL=re.compile(r'(url|endpoint)$',re.I); CRED=re.compile(r'(secret|token|password|privateKey|authorizationCode|assertion)$',re.I)
def walk(x,path='$',key='',ledger=None):
 if isinstance(x,dict): return {k:walk(v,f'{path}.{k}',k,ledger) for k,v in x.items()}
 if isinstance(x,list): return [walk(v,f'{path}[{i}]',key,ledger) for i,v in enumerate(x)]
 if isinstance(x,str) and P.match(x):
  if URL.search(key): v=f'https://{key.lower()}.synthetic.invalid/{uuid.uuid5(NS,path)}'
  elif CRED.search(key): v='synthetic-not-a-credential-'+hashlib.sha256(path.encode()).hexdigest()[:16]
  elif ID.search(key): v=str(uuid.uuid5(NS,path))
  else: v='synthetic-'+hashlib.sha256(path.encode()).hexdigest()[:16]
  ledger.append({'path':path,'placeholderFingerprint':hashlib.sha256(x.encode()).hexdigest()[:12],'syntheticValue':v}); return v
 return x
def main():
 a=argparse.ArgumentParser(); a.add_argument('input'); a.add_argument('-o','--output',required=True); a.add_argument('--ledger',required=True); z=a.parse_args(); d=json.load(open(z.input)); l=[]; o=walk(d,ledger=l); o.update({'synthetic':True,'artifactClass':'synthetic-test-fixture','productionUseAllowed':False,'credentialStatus':'non-authenticating-test-value','consentState':'ungranted','health':'simulation-only','generatedBy':'agent365-synthetic-credential-surrogate-generator'}); json.dump(o,open(z.output,'w'),indent=2); json.dump({'synthetic':True,'entries':l},open(z.ledger,'w'),indent=2)
if __name__=='__main__': main()
