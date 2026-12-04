#!/usr/bin/env python3
"""Snapshot a Vault's structure for restore verification. Stores hashes, never values.

usage: vault_snap.py snap <addr> <outfile|->     (token from VAULT_TOKEN; "-" = JSON to stdout)
       vault_snap.py diff <a.json> <b.json>

Shipped with the hashivault role (backup.yml / verify_restore.yml); also at solti-dev bin/vault-snap.py.

Sensitivity (for disclosure decisions):
  Code    - NOT sensitive. Generic; no hosts, tokens or lab specifics. Safe to publish.
  Input   - SENSITIVE. VAULT_TOKEN (admin-level read). The <addr> reveals a hostname.
  Output  - MILDLY SENSITIVE. Manifests contain no secret values, but they do contain:
            * every KV path, policy name, AppRole role and userpass user (a map of the lab)
            * unsalted SHA-256 of each secret's data: not reversible, but allows offline
              guess-checking of weak/low-entropy secrets
            Keep manifests 0600 and out of public repos, like the backup archives they describe.
            Possible hardening: HMAC the hashes with a key from the vault keys file.
"""
import hashlib, json, os, ssl, sys, urllib.request, urllib.error

def h(obj):
    return hashlib.sha256(json.dumps(obj, sort_keys=True).encode()).hexdigest()

def get(addr, path, method="GET"):
    req = urllib.request.Request(f"{addr}/v1/{path}", method=method,
                                 headers={"X-Vault-Token": os.environ["VAULT_TOKEN"]})
    ctx = ssl.create_default_context() if addr.startswith("https") else None
    try:
        with urllib.request.urlopen(req, context=ctx, timeout=15) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        if e.code == 404:
            return None
        raise SystemExit(f"FAIL {method} {path}: HTTP {e.code}")

def lst(addr, path):
    r = get(addr, path + "?list=true")
    return r["data"]["keys"] if r else []

def walk_kv(addr, mount, prefix=""):
    out = {}
    for k in lst(addr, f"{mount}/metadata/{prefix}"):
        if k.endswith("/"):
            out.update(walk_kv(addr, mount, prefix + k))
            continue
        p = prefix + k
        meta = get(addr, f"{mount}/metadata/{p}")["data"]
        data = get(addr, f"{mount}/data/{p}")
        out[p] = {
            "current_version": meta["current_version"],
            "versions": sorted(meta["versions"].keys(), key=int),
            "deleted": data is None,
            "data_sha": h(data["data"]["data"]) if data else None,
        }
    return out

def snap(addr, outfile):
    health = get(addr, "sys/health")
    if health["sealed"]:
        raise SystemExit("FAIL: sealed")
    mounts = get(addr, "sys/mounts")["data"]
    auth = get(addr, "sys/auth")["data"]
    s = {
        "version": health["version"],
        "mounts": {k: {"type": v["type"], "options": v.get("options")} for k, v in mounts.items()},
        "auth": {k: v["type"] for k, v in auth.items()},
        "policies": {p: h(get(addr, f"sys/policies/acl/{p}")["data"]["policy"])
                     for p in lst(addr, "sys/policies/acl")},
        "kv": {},
        "approle_roles": lst(addr, "auth/approle/role") if "approle/" in auth else [],
        "userpass_users": lst(addr, "auth/userpass/users") if "userpass/" in auth else [],
    }
    for m, v in mounts.items():
        if v["type"] == "kv" and (v.get("options") or {}).get("version") == "2":
            s["kv"][m.rstrip("/")] = walk_kv(addr, m.rstrip("/"))
    if outfile == "-":
        json.dump(s, sys.stdout, sort_keys=True)
    else:
        fd = os.open(outfile, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w") as f:
            json.dump(s, f, indent=1, sort_keys=True)
    n = sum(len(x) for x in s["kv"].values())
    print(f"snap {addr}: version={s['version']} secrets={n} policies={len(s['policies'])} "
          f"auth={sorted(s['auth'])} approle_roles={len(s['approle_roles'])} users={len(s['userpass_users'])}",
          file=sys.stderr)

def diff(a_file, b_file):
    a, b = json.load(open(a_file)), json.load(open(b_file))
    bad = 0
    for key in ("version", "mounts", "auth", "policies", "approle_roles", "userpass_users"):
        ok = a[key] == b[key]
        bad += not ok
        print(f"{'OK  ' if ok else 'DIFF'} {key}")
    for m in sorted(set(a["kv"]) | set(b["kv"])):
        A, B = a["kv"].get(m, {}), b["kv"].get(m, {})
        miss, extra = sorted(set(A) - set(B)), sorted(set(B) - set(A))
        changed = sorted(p for p in set(A) & set(B) if A[p] != B[p])
        same = len(set(A) & set(B)) - len(changed)
        print(f"{'OK  ' if not (miss or extra or changed) else 'DIFF'} kv {m}: {same} identical, "
              f"{len(miss)} missing, {len(extra)} extra, {len(changed)} changed")
        for p in miss: print(f"     missing: {p}")
        for p in extra: print(f"     extra:   {p}")
        for p in changed: print(f"     changed: {p}")
        bad += bool(miss or extra or changed)
    print("RESULT:", "PASS" if not bad else f"FAIL ({bad} sections differ)")
    return 1 if bad else 0

if __name__ == "__main__":
    if sys.argv[1] == "snap":
        snap(sys.argv[2], sys.argv[3])
    else:
        sys.exit(diff(sys.argv[2], sys.argv[3]))
