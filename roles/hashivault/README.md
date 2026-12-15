# hashivault role

HashiCorp Vault deployment and lifecycle management for solti-docker.

## Architecture

All vault operations are standalone task files callable via `svc-manage.sh`. Only
`prepare/deploy/remove` go through `main.yml`. Everything else — verify, import, token
management — is a task file invoked directly via `tasks_from`. New operational tasks
can be added by dropping a `.yml` file into `tasks/` with no plumbing changes elsewhere.

## Token Tiers

| Token | File | Policy | TTL | Who holds it | Used for |
| --- | --- | --- | --- | --- | --- |
| Root | `{host}-vault-keys.json` (`vault_unseal_keys_dir`) | superuser | none | Human only | `configure`, `initialize`, `rotate_*` |
| Admin | `{host}-vault-admin-token.txt` | `admin`: `*` rw+sudo | 720h | Human only | `VAULT_TOKEN` from `LabProvision`; group_vars Vault lookups at deploy; ad-hoc ops |
| Importer | `{host}-vault-importer-token.txt` | `importer`: `kv/data/{infrastructure,runtime}/*` create/read/update | 720h | Import agents | `import` — writing secrets to KV |
| Service | `{host}-vault-service-token.txt` | `readonly`: `kv/*` read | 2160h | Deploy agents | service credential lookups |

Token files live in `vault_keys_output_dir` (`~/.secrets/vault-secrets/`) on the controller.
TTLs come from `vault_policies` in `defaults/main.yml`.

Root and admin tokens are human-only. Agents use importer (write) or service (read) tokens.
Giving an agent the admin token (`path "*"` + sudo) allows policy changes, token creation,
and auth method management — far beyond what any agent should need.

## Full Lifecycle

```
deploy → initialize → unseal → configure → rotate_read_token → rotate_admin_token → verify_token → import
```

Each step is a separate manual action. **Order matters** — configure must run before
token rotation (policies must exist), and verify/import depend on the KV engine being enabled.

## Commands

All commands run from the `solti-docker/` directory. Use `-i inventory/<host>.yml` to target a specific host.

### Service Lifecycle

```bash
# 1. Deploy container
./svc-manage.sh -i inventory/hosts/<host>.yml hashivault deploy

# 2. Initialize (one-time — generates unseal keys and root token)
./svc-manage.sh -i inventory/hosts/<host>.yml hashivault initialize
#   → writes ~/.super-secrets/vault-secrets/<host>-vault-keys.json   (vault_unseal_keys_dir)
#   → writes ~/.secrets/vault-secrets/<host>-vault-admin-credentials.txt

# 3. Unseal (required after every container restart)
./svc-manage.sh -i inventory/hosts/<host>.yml hashivault unseal

# 4. Configure (KV engine, policies, auth methods — run once after initialize)
VAULT_ADMIN_PASSWORD=yourpassword ./svc-manage.sh -i inventory/hosts/<host>.yml hashivault configure
```

### Token Management

#### Rotate (renew) a token

```bash
# 5. Service (readonly) token — 2160h (90d)
./svc-manage.sh -i inventory/hosts/<host>.yml hashivault rotate_read_token

# 6. Importer token (write to kv/infrastructure/*, kv/runtime/*) — 720h (30d)
./svc-manage.sh -i inventory/hosts/<host>.yml hashivault rotate_importer_token

# 7. Admin token (human only — full access) — 720h (30d)
./svc-manage.sh -i inventory/hosts/<host>.yml hashivault rotate_admin_token

# Different TTL for this one rotation (any of the three):
./svc-manage.sh -i inventory/hosts/<host>.yml hashivault rotate_admin_token -e vault_token_ttl=2160h
```

How rotation works:

- It authenticates with the **root token** from `{vault_unseal_keys_dir}/{host}-vault-keys.json`,
  not with `VAULT_TOKEN` — so it works when every token has already expired.
- It revokes the old token by its `ACCESSOR=` (skipped on first run when no file exists), creates
  a new one with the policy's TTL, and rewrites the same file with `TOKEN=` and `ACCESSOR=`.
- Nothing else needs editing: `~/.secrets/vault-env/home` reads `TOKEN=` from the admin file, so
  `source ~/.secrets/LabProvision` picks up the new admin token.
- Tokens expire **silently** — symptom is `permission denied` / `invalid token` from Vault, or a
  role's Vault lookup failing. Check `token_status` before long sessions; the admin token is the
  one that blocks day-to-day work.
- TTLs above Vault's token max TTL are capped by Vault; `token_status` shows what you actually got.
  The cap is `vault_token_max_ttl` (default `2160h`; Vault's own default is 768h), set by
  `configure` via `tune_token_ttl`. Raise it on a running Vault without re-running `configure`
  (which would reset the admin user's password), then rotate so tokens pick it up:

  ```bash
  ./svc-manage.sh -i inventory/hosts/<host>.yml hashivault tune_token_ttl
  ```

#### Test all three tokens

```bash
source ~/.secrets/LabProvision

# 1. Validity + remaining TTL of admin, importer, readonly (read-only, no root token)
./svc-manage.sh -i inventory/hosts/<host>.yml hashivault token_status
#   ADMIN TOKEN:    VALID | display=token-admin-ops | policies=admin,default | ttl=720.0h remaining | expires=...
#   IMPORTER TOKEN: INVALID or EXPIRED          ← rotate it
#   READONLY TOKEN: FILE MISSING (...) — run rotate_read_token

# 2. Behaviour of admin + readonly (canary secret: admin write/read, readonly read,
#    readonly write and delete must be denied, canary deleted after)
./svc-manage.sh -i inventory/hosts/<host>.yml hashivault verify_token

# 3. Importer permissions — verify_token doesn't cover it yet; ask Vault what the token may do
#    (sys/capabilities-self: no data read or written)
IMPORTER=$(grep ^TOKEN ~/.secrets/vault-secrets/<host>-vault-importer-token.txt | cut -d= -f2)
curl -s -H "X-Vault-Token: $IMPORTER" -X POST "$VAULT_ADDR/v1/sys/capabilities-self" \
  -d '{"paths":["kv/data/infrastructure/x","kv/data/runtime/x","kv/data/hosts/x","sys/policies/acl/x"]}' | jq
#   expect: infrastructure + runtime → ["create","read","update"]; hosts + sys/policies → ["deny"]
```

The same `capabilities-self` call works with any token — swap in the admin or service token file.

### Secret Import

```bash
# 8. Import secrets (uses importer token — scoped write to kv/infrastructure/*, kv/runtime/*)
export VAULT_TOKEN=$(grep ^TOKEN ~/.secrets/vault-secrets/<host>-vault-importer-token.txt | cut -d= -f2)
export VAULT_ADDR=https://vault.example.com
LAB_SECRETS=~/.secrets/LabSecrets.yml ./svc-manage.sh -i inventory/hosts/<host>.yml hashivault import

# Overwrite existing secrets
VAULT_OVERWRITE=true LAB_SECRETS=~/.secrets/LabSecrets.yml \
  ./svc-manage.sh -i inventory/hosts/<host>.yml hashivault import

# Import a specific file
./svc-manage.sh -i inventory/hosts/<host>.yml hashivault import -e vault_import_file=~/.secrets/staging.yml
```

### Verification

```bash
# Health check + KV round-trip test (uses root token from keys file)
./svc-manage.sh -i inventory/hosts/<host>.yml hashivault verify
```

### Backup, Restore, Verify Restore

Tested from a production Vault to a second Docker host and to a macOS laptop (OrbStack): every
secret identical; the backup stops Vault for about 5 seconds, restore + verify take about 12.

```bash
# Backup (file storage: stops Vault for a few seconds, tars data/, restarts, unseals, confirms).
# Writes vault-filedata-<ts>.tar.gz + .manifest.json (structure + value hashes, never values).
./svc-manage.sh -i inventory/hosts/<host>.yml -h <host> hashivault backup \
    -e hashivault_backup_dir=/mnt/backups/hashivault -e hashivault_backup_fetch=true
#   fetch=true also copies both files to the controller (~/vault-backups/)

# Restore the newest ~/vault-backups/ archive into another host's (deployed, empty) Vault.
# Source host comes from the manifest → unseals with {vault_unseal_keys_dir}/<source>-vault-keys.json, then runs verify_restore.
./svc-manage.sh -i inventory/hosts/<host>.yml -h <host> hashivault restore
./svc-manage.sh ... hashivault restore -e hashivault_restore_file=~/vault-backups/vault-filedata-<ts>.tar.gz
./svc-manage.sh ... hashivault restore -e hashivault_restore_replace=true   # refresh: old data/ → data.replaced-<ts>/

# Verify alone (compares against the manifest; fails on any difference)
./svc-manage.sh ... hashivault verify_restore -e hashivault_restore_manifest=~/vault-backups/<name>.manifest.json \
    -e _snapshot_token_file=~/.secrets/vault-secrets/<source>-vault-admin-token.txt
```

- `restore` refuses a non-empty `data/` (unless `replace=true`) and refuses more than one host per run.
- A restored Vault is a **full copy**: same secrets, tokens, policies and unseal keys as the source.
  Treat it as read-only; writes to it are lost on the next refresh.
- Raft storage still uses `_backup_raft.yml` (online snapshot); `restore.yml` is file-storage only.
- Comparison logic: `files/vault_snap.py`.

**Isolated / laptop copy** (no Traefik, localhost only) — inventory for that host:

```yaml
docker_ingress: ports          # → 127.0.0.1:8200, no Traefik, no backend_storage
docker_host_macos: true        # macOS + OrbStack
```

`docker_ingress: orbstack` also works (`http://hashivault.orb.local`). The derived vars
`hashivault_traefik` / `hashivault_networks` / `hashivault_publish` can still be set directly.

**Read-only copy on another machine** (e.g. a laptop for travel): give the copy its own inventory
name, then refresh it with the same three steps each time:

```bash
./svc-manage.sh -i inventory/hosts/<laptop>.yml -h <copy> hashivault deploy     # first time only
./svc-manage.sh -i inventory/hosts/<host>.yml -h <host> hashivault backup -e hashivault_backup_fetch=true
./svc-manage.sh -i inventory/hosts/<laptop>.yml -h <copy> hashivault restore    # -e hashivault_restore_replace=true to refresh
```

- **Unsealing.** A restored copy is sealed with the *source's* keys, so its inventory sets
  `vault_keys_file: "{{ vault_unseal_keys_dir }}/<source>-vault-keys.json"`. The copy seals on
  every container restart; unseal with `hashivault unseal` from a controller holding the keys.
  Keys are read on the **controller**, never copied to the copy's host. On the laptop itself, point
  `VAULT_UNSEAL_KEYS_DIR` at the keys (e.g. an encrypted USB) and add `-e ansible_connection=local`.
  Check first: `curl -s http://127.0.0.1:8200/v1/sys/seal-status`.
- Never run `unseal_on_boot` on a copy: it writes the keys onto the Vault host.
- Treat the copy as read-only (it has the source's admin token); writes are lost on the next refresh.
- Write the steps for your site down as a runbook and note when they were last tested.

## Loading Tokens

```bash
export VAULT_ADDR=https://vault.example.com

# Service deployments — readonly token (deploy agents)
export VAULT_TOKEN=$(grep ^TOKEN ~/.secrets/vault-secrets/<host>-vault-service-token.txt | cut -d= -f2)
./svc-manage.sh -i inventory/hosts/<host>.yml redis deploy

# Import / write secrets — importer token (import agents)
export VAULT_TOKEN=$(grep ^TOKEN ~/.secrets/vault-secrets/<host>-vault-importer-token.txt | cut -d= -f2)
LAB_SECRETS=~/.secrets/LabSecrets.yml ./svc-manage.sh -i inventory/hosts/<host>.yml hashivault import

# Ad-hoc operator work — admin token (human only)
export VAULT_TOKEN=$(grep ^TOKEN ~/.secrets/vault-secrets/<host>-vault-admin-token.txt | cut -d= -f2)
```

## Token File Format

```
TOKEN=hvs.CAESIxxxxxx
ACCESSOR=abc123def456
```

Both values written by `rotate_read_token` / `rotate_admin_token`. Accessor is used
to revoke the old token on next rotation without needing the token value itself.

## Secret Store Layout

KV v2, two namespaces under the `kv/` mount:

### `kv/infrastructure/` — human-managed, imported from a YAML file

Written by the `import` task from a secrets file (e.g. `~/.secrets/LabSecrets.yml`):

```
kv/infrastructure/docker-host/redis    → {password: ...}
kv/infrastructure/docker-host/grafana  → {admin_user: ..., admin_password: ...}
kv/infrastructure/site/linode          → {token: ...}
```

File structure → Vault path: `<host>: <service>: <key>: value` maps to
`kv/infrastructure/<host>/<service>` with each key as a field.

### `kv/runtime/` — machine-generated, written by Ansible configure tasks

Written by role configure tasks (rustfs, mongodb) after service deploy. Never
imported from LabSecrets — these are credentials Ansible generates or reads
from the running service:

```text
kv/runtime/<host>/<app>/mongodb → {uri: ...}
kv/runtime/<host>/<app>/rustfs  → {access_key: ..., secret_key: ...}
```

## Import Idempotency

- **First run**: all paths written, exits 0
- **Re-run without `vault_overwrite`**: any existing path prints `CONFLICT`, all conflicts collected, exits 1
- **Re-run with `vault_overwrite=true`**: existing paths overwritten, exits 0

## Key Files

| File | Purpose |
|------|---------|
| `defaults/main.yml` | All defaults including TTLs, token file paths |
| `tasks/rotate_token.yml` | Parameterized rotation logic (shared) |
| `tasks/rotate_read_token.yml` | Rotate service (readonly) token — deploy agents |
| `tasks/rotate_importer_token.yml` | Rotate importer token — import agents |
| `tasks/rotate_admin_token.yml` | Rotate admin token — human operators only |
| `tasks/tune_token_ttl.yml` | Token auth max lease TTL (`vault_token_max_ttl`); included by `configure`, idempotent |
| `tasks/token_status.yml` | Display current token state (read-only) |
| `tasks/verify_token.yml` | Canary behavioral test — confirms policy enforcement |
| `tasks/verify.yml` | Health check + KV round-trip test |
| `tasks/import.yml` | Read YAML secrets → write to Vault KV |
| `templates/vault-import.sh.j2` | Bash script generated at import time |
| `~/.super-secrets/vault-secrets/<host>-vault-keys.json` | Unseal keys + root token. Break-glass: `vault_unseal_keys_dir` (env `VAULT_UNSEAL_KEYS_DIR`, e.g. an encrypted USB), kept apart from the daily tokens |
| `~/.secrets/vault-secrets/<host>-vault-service-token.txt` | Readonly token + accessor (deploy agents) |
| `~/.secrets/vault-secrets/<host>-vault-importer-token.txt` | Importer token + accessor (import agents) |
| `~/.secrets/vault-secrets/<host>-vault-admin-token.txt` | Admin token + accessor (human only) |
| `~/.secrets/LabSecrets.yml` | Source of truth for secrets to import |

## Adding New Tasks

Drop a `.yml` file in `tasks/`. It becomes callable immediately:

```bash
./svc-manage.sh -i inventory/hosts/<host>.yml hashivault <your_task>
```

No changes to `main.yml`, `svc-manage.sh`, or any other file required.
Examples of tasks that fit this pattern: `token_status`, `rotate_read_token`, `verify_token` —
any operational, diagnostic, or maintenance action that isn't a state change.
