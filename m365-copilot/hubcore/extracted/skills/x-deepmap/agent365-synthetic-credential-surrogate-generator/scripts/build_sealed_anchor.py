#!/usr/bin/env python3
"""Build a sanitized sealed-reference anchor from approved vault metadata. Never accepts raw credentials."""
import argparse, hashlib, json, re
FORBIDDEN = re.compile(r'(secret(Value)?|accessToken|refreshToken|authorizationCode|privateKey|password|cookie|assertion|rawValue)$', re.I)

def contains_forbidden(x):
    if isinstance(x, dict):
        return any((FORBIDDEN.search(str(k)) and v not in (None, '', '[REDACTED]')) or contains_forbidden(v) for k, v in x.items())
    if isinstance(x, list): return any(contains_forbidden(v) for v in x)
    return False

def main():
    p=argparse.ArgumentParser()
    p.add_argument('metadata')
    p.add_argument('-o','--output',required=True)
    a=p.parse_args()
    data=json.load(open(a.metadata,encoding='utf-8'))
    if contains_forbidden(data): raise SystemExit('raw credential material is not accepted')
    required=['vaultReference','vaultProvider','quarantineEventId','approvalReference']
    missing=[k for k in required if not data.get(k)]
    if missing: raise SystemExit('missing required metadata: '+', '.join(missing))
    out={
      'anchorStatus':'sealed-reference',
      'rawValueIncluded':False,
      'trainingUseAllowed':False,
      'surrogateCompletionInput':'sanitized-metadata-only',
      **{k:v for k,v in data.items() if not FORBIDDEN.search(str(k))}
    }
    canonical=json.dumps(out,sort_keys=True,separators=(',',':')).encode()
    out['anchorDigest']=hashlib.sha256(canonical).hexdigest()
    json.dump(out,open(a.output,'w',encoding='utf-8'),indent=2)

if __name__=='__main__': main()
