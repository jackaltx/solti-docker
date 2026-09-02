# hashivault role

HashiCorp Vault deployment and lifecycle management for solti-docker.

## Full Lifecycle

```
deploy → initialize → unseal → configure → verify → import
```

Each step is a separate manual action. **Order is required** — verify and import depend
on configure having been run (KV engine must be enabled first).

## Commands

All run from the `solti-docker/` directory. Default target is `hashivault_svc` inventory group.

```bash
# 1. Deploy container
./svc-manage.sh -h dockarr hashivault deploy

# 2. Initialize (one-time — generates unseal keys and root token)
./svc-manage.sh -h dockarr hashivault initialize
#   → writes ~/.secrets/vault-secrets/dockarr-vault-keys.json
#   → writes ~/.secrets/vault-secrets/dockarr-vault-admin-credentials.txt

# 3. Unseal (after every container restart)
./svc-manage.sh -h dockarr hashivault unseal

# 4. Configure (KV engine, policies, auth methods)
VAULT_ADMIN_PASSWORD=yourpassword ./svc-manage.sh -h dockarr hashivault configure

# 5. Verify (health check + KV round-trip test)
./svc-manage.sh -h dockarr hashivault verify
#   → writes {"test_key": "vault-verify-ok", "round_trip": "confirmed"} to kv/hosts/ansible-verify/ansible-verify
#   → reads it back, asserts values match
#   → deletes fixture

# 6. Import secrets from LabSecrets.yml
./svc-manage.sh -h dockarr hashivault import
#   → reads ~/.secrets/LabSecrets.yml (override: -e vault_import_file=<path>)
#   → writes kv/hosts/<host>/<service> for each entry
#   → FAILS on conflict unless vault_overwrite=true

# Overwrite existing secrets
./svc-manage.sh -h dockarr hashivault import -e vault_overwrite=true

# Import a different secrets file
./svc-manage.sh -h dockarr hashivault import -e vault_import_file=~/.secrets/staging.yml
```

## Secret Store Layout

KV v2, path `kv/hosts/<host>/<service>`:

```
kv/hosts/dockarr/redis      → {password: ...}
kv/hosts/dockarr/grafana    → {admin_user: ..., admin_password: ...}
kv/hosts/bot-test/mongodb   → {root_user: ..., root_password: ...}
kv/hosts/mylab/linode       → {token: ...}
...
```

Mirrors the 3-level structure in `~/.secrets/LabSecrets.yml`:

```yaml
host:
  service:
    key: value
```

## Import Idempotency

- **First run**: all paths written, exits 0
- **Re-run without `vault_overwrite`**: any existing path prints `CONFLICT`, all conflicts collected, exits 1
- **Re-run with `vault_overwrite=true`**: existing paths overwritten, exits 0
- No prompts — use the extra-var or `VAULT_OVERWRITE=true` env var

## Key Files

| File | Purpose |
|------|---------|
| `defaults/main.yml` | All defaults including `vault_import_file`, `vault_overwrite` |
| `tasks/verify.yml` | Health check + KV round-trip test |
| `tasks/import.yml` | Read YAML secrets → write to Vault KV |
| `templates/vault-import.sh.j2` | Bash script generated at import time |
| `~/.secrets/vault-secrets/<host>-vault-keys.json` | Unseal keys + root token (controller-local) |
| `~/.secrets/LabSecrets.yml` | Source of truth for secrets to import |

## Vault Topology

| Host | Role | Status |
|------|------|--------|
| dockarr | Primary | Deploy here first |
| truenas | HA failover | Future sprint |
| firefly/podma | Podman/RHEL effort | Deferred |
