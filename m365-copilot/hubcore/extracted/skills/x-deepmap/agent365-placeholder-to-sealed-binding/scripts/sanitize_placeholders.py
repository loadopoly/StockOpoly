#!/usr/bin/env python3
import argparse, hashlib, json, re
P = re.compile(r'^(?:surr-|sim-|<YOUR_|\$\{)')
S = re.compile(r'(secret|access.?token|refresh.?token|authorization.?code|private.?key|password|cookie|assertion)', re.I)
def walk(x,path='$',manifest=None):
    manifest=manifest if manifest is not None else []
    if isinstance(x,dict):
        out={}
        for k,v in x.items():
            p=f'{path}.{k}'
            if S.search(k) and v not in (None,'','[REDACTED]'):
                manifest.append({'path':p,'status':'rejected-credential','fingerprint':hashlib.sha256(str(v).encode()).hexdigest()[:12]})
                out[k]='[REDACTED-PROHIBITED]'
            else: out[k]=walk(v,p,manifest)
        return out
    if isinstance(x,list): return [walk(v,f'{path}[{i}]',manifest) for i,v in enumerate(x)]
    if isinstance(x,str) and P.match(x):
        manifest.append({'path':path,'status':'unresolved','placeholderFingerprint':hashlib.sha256(x.encode()).hexdigest()[:12]})
        return None
    return x
def main():
    a=argparse.ArgumentParser(); a.add_argument('input'); a.add_argument('-o','--output',required=True); a.add_argument('--manifest',required=True); z=a.parse_args()
    data=json.load(open(z.input)); m=[]; clean=walk(data,manifest=m)
    json.dump(clean,open(z.output,'w'),indent=2); json.dump({'entries':m},open(z.manifest,'w'),indent=2)
if __name__=='__main__': main()
