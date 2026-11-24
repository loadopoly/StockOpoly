#!/usr/bin/env python3
"""Extract non-secret credential anchor metadata. Raw values are never written."""
import argparse, hashlib, json, re
KEY = re.compile(r'(secret|token|password|privateKey|authorizationCode|assertion|vault|connectionReference|managedIdentity|certificate|thumbprint|keyId)', re.I)
RAW = re.compile(r'(secret|token|password|privateKey|authorizationCode|assertion|cookie)', re.I)

def category_for(key):
    k = key.lower()
    if 'vault' in k: return 'vaultReference'
    if 'connection' in k: return 'connectionReference'
    if 'identity' in k: return 'managedIdentity'
    if any(t in k for t in ('certificate','thumbprint','keyid')): return 'certificateBinding'
    if 'token' in k: return 'tokenReference'
    return 'secretReference'

def walk(x, path='$', out=None):
    out = out if out is not None else []
    if isinstance(x, dict):
        for k, v in x.items():
            p = f'{path}.{k}'
            if KEY.search(k) and v not in (None, '', '[REDACTED]'):
                raw = str(v)
                out.append({
                    'anchorId': 'anchor-' + hashlib.sha256(p.encode()).hexdigest()[:12],
                    'category': category_for(k),
                    'sourcePath': p,
                    'valueFingerprint': hashlib.sha256(raw.encode()).hexdigest()[:12],
                    'valueLength': len(raw),
                    'state': 'sensitive-anchor-detected' if RAW.search(k) else 'candidate',
                    'rawValueIncluded': False
                })
            walk(v, p, out)
    elif isinstance(x, list):
        for i, v in enumerate(x): walk(v, f'{path}[{i}]', out)
    return out

def main():
    p = argparse.ArgumentParser()
    p.add_argument('input')
    p.add_argument('-o', '--output', required=True)
    a = p.parse_args()
    data = json.load(open(a.input, encoding='utf-8'))
    anchors = walk(data)
    json.dump({'containsRawValues': False, 'quarantineRequired': any(x['state']=='sensitive-anchor-detected' for x in anchors), 'anchors': anchors}, open(a.output, 'w', encoding='utf-8'), indent=2)

if __name__ == '__main__': main()
