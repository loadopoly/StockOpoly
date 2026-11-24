#!/usr/bin/env python3
import argparse, copy, hashlib, json, re, uuid
NS=uuid.UUID('f2f6f1d5-2e9b-5f5d-ae79-b30c8322e8fd')
P=re.compile(r'^(?:surr-|sim-|<YOUR_|\$\{)')
ID=re.compile(r'(tenantId|environmentId|clientId|applicationObjectId|servicePrincipalId|resourceServicePrincipalId|referenceId|connectionReferenceId|registrationId)$',re.I)
URL=re.compile(r'(url|endpoint)$',re.I)
CRED=re.compile(r'(secret|token|password|privateKey|authorizationCode|assertion)$',re.I)
def anchors(obj): return {str(obj.get(k)).lower() for k in ('kind','logicalName','environment','workload','serverName','connectorName') if obj.get(k)}
def expected(path,key):
 s=(path+' '+key).lower()
 for kind,terms in [('mcpRegistration',['mcp','registration']),('oauthReference',['oauth','vault','connectionreference']),('environment',['environment']),('servicePrincipal',['serviceprincipal']),('application',['clientid','application']),('tenant',['tenant'])]:
  if any(t in s for t in terms): return kind
 return None
def synth(path,key,candidate):
 seed=path+'|'+str(candidate.get('sourceId',''))+'|'+str(candidate.get('logicalName',''))
 u=uuid.uuid5(NS,seed)
 if URL.search(key): return f'https://{(candidate.get("workload") or key).lower()}.synthetic.invalid/{u}'
 if CRED.search(key): return 'synthetic-not-a-credential-'+hashlib.sha256(seed.encode()).hexdigest()[:16]
 if 'vault' in key.lower() or 'reference' in key.lower(): return f'https://synthetic-vault.invalid/references/{u}'
 if ID.search(key): return str(u)
 return 'synthetic-'+hashlib.sha256(seed.encode()).hexdigest()[:16]
def main():
 a=argparse.ArgumentParser(); a.add_argument('fixture'); a.add_argument('sources'); a.add_argument('-o','--output',required=True); a.add_argument('--ledger',required=True); z=a.parse_args()
 fixture=json.load(open(z.fixture)); src=json.load(open(z.sources)); objs=src.get('objects',[]); ledger=[]
 def walk(x,path='$',key=''):
  if isinstance(x,dict): return {k:walk(v,f'{path}.{k}',k) for k,v in x.items()}
  if isinstance(x,list): return [walk(v,f'{path}[{i}]',key) for i,v in enumerate(x)]
  if isinstance(x,str) and P.match(x):
   kind=expected(path,key); c=[o for o in objs if not kind or o.get('kind')==kind]
   if len(c)==1:
    v=synth(path,key,c[0]); ledger.append({'path':path,'status':'relationally-resolved','sourceId':c[0].get('sourceId'),'syntheticValue':v}); return v
   ledger.append({'path':path,'status':'unresolved' if not c else 'ambiguous','candidateCount':len(c)}); return None
  return x
 out=walk(fixture)
 out.update({'synthetic':True,'artifactClass':'relational-synthetic-test-fixture','productionUseAllowed':False,'credentialStatus':'non-authenticating-test-value','sourceRoot':src.get('sourceRoot'),'consentState':'ungranted','health':'simulation-only','generatedBy':'agent365-synthetic-credential-surrogate-generator'})
 json.dump(out,open(z.output,'w'),indent=2); json.dump({'sourceRoot':src.get('sourceRoot'),'entries':ledger},open(z.ledger,'w'),indent=2)
if __name__=='__main__': main()
