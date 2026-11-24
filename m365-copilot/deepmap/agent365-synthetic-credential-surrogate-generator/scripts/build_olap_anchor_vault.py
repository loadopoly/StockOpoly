#!/usr/bin/env python3
"""Build a local SQLite OLAP metadata vault. Never accepts or stores raw credentials."""
import argparse, json, os, re, sqlite3
FORBIDDEN=re.compile(r'(secret(Value)?|accessToken|refreshToken|authorizationCode|privateKey|password|cookie|assertion|rawValue)$',re.I)
def has_raw(x):
    if isinstance(x,dict): return any((FORBIDDEN.search(str(k)) and v not in (None,'','[REDACTED]')) or has_raw(v) for k,v in x.items())
    if isinstance(x,list): return any(has_raw(v) for v in x)
    return False
def main():
    p=argparse.ArgumentParser(); p.add_argument('anchors'); p.add_argument('-o','--output',required=True); a=p.parse_args()
    data=json.load(open(a.anchors,encoding='utf-8'))
    if has_raw(data): raise SystemExit('raw credential material is not accepted')
    if os.path.exists(a.output): os.remove(a.output)
    con=sqlite3.connect(a.output)
    con.executescript('''
      PRAGMA journal_mode=DELETE;
      CREATE TABLE credential_anchor(
        anchor_id TEXT PRIMARY KEY,
        category TEXT,
        source_path TEXT,
        tenant_id TEXT,
        environment_id TEXT,
        provider TEXT,
        connector TEXT,
        client_id TEXT,
        resource_service_principal_id TEXT,
        vault_reference TEXT,
        key_id_or_version TEXT,
        value_fingerprint TEXT,
        value_length INTEGER,
        state TEXT,
        expires_at TEXT,
        raw_value_included INTEGER NOT NULL DEFAULT 0 CHECK(raw_value_included=0)
      );
      CREATE TABLE audit_event(event_id INTEGER PRIMARY KEY AUTOINCREMENT, anchor_id TEXT, action TEXT, event_time TEXT DEFAULT CURRENT_TIMESTAMP);
      CREATE VIEW anchor_expiry_summary AS SELECT state, expires_at, COUNT(*) AS anchor_count FROM credential_anchor GROUP BY state, expires_at;
    ''')
    for x in data.get('anchors',data.get('entries',[])):
      con.execute('INSERT INTO credential_anchor VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,0)',(
        x.get('anchorId'),x.get('category'),x.get('sourcePath'),x.get('tenantId'),x.get('environmentId'),x.get('provider'),x.get('connector'),x.get('clientId'),x.get('resourceServicePrincipalId'),x.get('vaultReference'),x.get('keyIdOrVersion'),x.get('valueFingerprint'),x.get('valueLength'),x.get('state'),x.get('expiresAt')))
      con.execute('INSERT INTO audit_event(anchor_id,action) VALUES (?,?)',(x.get('anchorId'),'insert'))
    con.commit(); con.close(); os.chmod(a.output,0o600)
if __name__=='__main__': main()
