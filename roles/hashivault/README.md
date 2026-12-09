# hashivault role

HashiCorp Vault deployment and lifecycle management for solti-docker.

## Architecture

All vault operations are standalone task files callable via `svc-manage.sh`. Only
`prepare/deploy/remove` go through `main.yml`. Everything else — verify, import, token
management — is a task file invoked directly via `tasks_from`. New operational tasks
can be added by dropping a `.yml` file into `tasks/` with no plumbing changes elsewhere.

## Token Tiers

| Token | File | Policy | Who holds it | Used for |
|-------|------|--------|--------------|----------|
| Root | `{host}-vault-keys.json` | superuser | Human only | `configure`, `initialize`, `rotate_*` |
| Admin | `{host}-vault-admin-token.txt` | `*` rw+sudo | Human only | Ad-hoc ops, emergency |
| Importer | `{host}-vault-importer-token.txt` | `kv/data/infrastructure/*` + `kv/data/runtime/*` write | Import agents | `import` — writing secrets to KV |
| Service | `{host}-vault-service-token.txt` | `kv/*` read | Deploy agents | `deploy` — service credential lookups |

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
./svc-manage.sh -i inventory/hosts/dockarr.yml hashivault deploy

# 2. Initialize (one-time — generates unseal keys and root token)
./svc-manage.sh -i inventory/hosts/dockarr.yml hashivault initialize
#   → writes ~/.super-secrets/vault-secrets/dockarr-vault-keys.json   (vault_unseal_keys_dir)
#   → writes ~/.secrets/vault-secrets/dockarr-vault-admin-credentials.txt

# 3. Unseal (required after every container restart)
./svc-manage.sh -i inventory/hosts/dockarr.yml hashivault unseal

# 4. Configure (KV engine, policies, auth methods — run once after initialize)
VAULT_ADMIN_PASSWORD=yourpassword ./svc-manage.sh -i inventory/hosts/dockarr.yml hashivault configure
```

### Token Management

```bash
# 5. Create/rotate service (readonly) token — 90d TTL default
./svc-manage.sh -i inventory/hosts/dockarr.yml hashivault rotate_read_token
./svc-manage.sh -i inventory/hosts/dockarr.yml hashivault rotate_read_token -e vault_service_token_ttl=4320h

# 6. Create/rotate importer token (agent write access to kv/hosts/*) — 30d TTL default
./svc-manage.sh -i inventory/hosts/dockarr.yml hashivault rotate_importer_token
./svc-manage.sh -i inventory/hosts/dockarr.yml hashivault rotate_importer_token -e vault_importer_token_ttl=168h

# 7. Create/rotate admin token (human only — full access) — 30d TTL default
./svc-manage.sh -i inventory/hosts/dockarr.yml hashivault rotate_admin_token
./svc-manage.sh -i inventory/hosts/dockarr.yml hashivault rotate_admin_token -e vault_admin_token_ttl=168h

# Check token state (no confirmation prompt, read-only)
./svc-manage.sh -i inventory/hosts/dockarr.yml hashivault token_status

# Verify token permissions behaviorally (canary write/read/deny test)
./svc-manage.sh -i inventory/hosts/dockarr.yml hashivault verify_token
```

Rotation revokes the previous token by accessor before issuing a new one. First run
(no file exists) skips revocation and just creates. Token files store both `TOKEN=` and
`ACCESSOR=` so rotation is safe even if you lose track of the old value.

### Secret Import

```bash
# 8. Import secrets (uses importer token — scoped write to kv/hosts/*)
export VAULT_TOKEN=$(grep ^TOKEN ~/.secrets/vault-secrets/dockarr-vault-importer-token.txt | cut -d= -f2)
export VAULT_ADDR=https://vault.example.com
LAB_SECRETS=~/.secrets/LabSecrets.yml ./svc-manage.sh -i inventory/hosts/dockarr.yml hashivault import

# Overwrite existing secrets
VAULT_OVERWRITE=true LAB_SECRETS=~/.secrets/LabSecrets.yml \
  ./svc-manage.sh -i inventory/hosts/dockarr.yml hashivault import

# Import a specific file
./svc-manage.sh -i inventory/hosts/dockarr.yml hashivault import -e vault_import_file=~/.secrets/staging.yml
```

### Verification

```bash
# Health check + KV round-trip test (uses root token from keys file)
./svc-manage.sh -i inventory/hosts/dockarr.yml hashivault verify
```

### Backup, Restore, Verify Restore

Tested 2026-12-03: dockarr → TrueNAS `vault-true`, 54/54 secrets identical; backup outage ~5s, restore + verify ~12s.
Tested 2026-12-04: dockarr → MacBook `vault-travel` (OrbStack), 54/54 identical; plain `unseal` after a restart also tested.

```bash
# Backup (file storage: stops Vault for a few seconds, tars data/, restarts, unseals, confirms).
# Writes vault-filedata-<ts>.tar.gz + .manifest.json (structure + value hashes, never values).
./svc-manage.sh -i inventory/hosts/dockarr.yml -h dockarr hashivault backup \
    -e hashivault_backup_dir=/mnt/backups/hashivault -e hashivault_backup_fetch=true
#   fetch=true also copies both files to the controller (~/vault-backups/)

# Restore the newest ~/vault-backups/ archive into another host's (deployed, empty) Vault.
# Source host comes from the manifest → unseals with {vault_unseal_keys_dir}/<source>-vault-keys.json, then runs verify_restore.
./svc-manage.sh -i inventory/hosts/truenas.yml -h truenas hashivault restore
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
- Comparison logic: `files/vault_snap.py` (also `solti-dev/bin/vault-snap.py` for ad-hoc use).

**Isolated / laptop copy** (no Traefik, localhost only) — inventory for that host:

```yaml
docker_ingress: ports          # → 127.0.0.1:8200, no Traefik, no backend_storage
docker_host_macos: true        # macOS + OrbStack
```

`docker_ingress: orbstack` also works (`http://hashivault.orb.local`). The derived vars
`hashivault_traefik` / `hashivault_networks` / `hashivault_publish` can still be set directly.

**Travel copy on the MacBook (`vault-travel`)** — an inventory alias for jackbook15 (one machine,
two names: `jackbook15` runs the dev services, `vault-travel` runs Vault), so the travel Vault has
its own identity and can move to a remote box by changing `ansible_host`. Refresh = the same
three steps every time (Mac awake: `caffeinate -dimsu -t 3600`):

```bash
./svc-manage.sh -i inventory/hosts/jackbook15.yml -h vault-travel hashivault deploy     # first time only
./svc-manage.sh -i inventory/hosts/dockarr.yml -h dockarr hashivault backup -e hashivault_backup_fetch=true
./svc-manage.sh -i inventory/hosts/jackbook15.yml -h vault-travel hashivault restore    # add -e hashivault_restore_replace=true to refresh
```

- **Unsealing.** A restored clone is sealed with the *source's* keys, so the inventory sets
  `vault_keys_file: "{{ vault_unseal_keys_dir }}/dockarr-vault-keys.json"` (TrueNAS too). The clone
  seals on every container restart (Mac reboot, OrbStack quit, redeploy; sleep does not); unseal
  with `hashivault unseal` from a controller holding the keys. The keys are read on the
  **controller**, never copied to the Mac's Vault. Check first:
  `curl -s http://127.0.0.1:8200/v1/sys/seal-status` (on the Mac).

  *From firefly (at home)* — keys from `~/.super-secrets/vault-secrets` (the default), SSH to the Mac:

  ```bash
  ./svc-manage.sh -i inventory/hosts/jackbook15.yml -h vault-travel hashivault unseal
  ```

  *From the Mac itself (travelling)* — keys from the encrypted USB. The inventory's
  `ansible_host: jackbook15.local` would make the Mac SSH to itself (fails: `Host key verification
  failed`), so connect locally. Quote the USB path (macOS volume names often have spaces):

  ```bash
  export VAULT_UNSEAL_KEYS_DIR="/Volumes/<usb>/<folder>/vault-secrets"
  ./svc-manage.sh -i inventory/hosts/jackbook15.yml -h vault-travel hashivault unseal -e ansible_connection=local
  unset VAULT_UNSEAL_KEYS_DIR   # then eject the USB
  ```

  Last tested: firefly 2026-12-04; Mac from USB 2026-12-09.
- Never run `unseal_on_boot` on the travel copy: it writes the keys onto the Vault host.
- Use it with `export LAB_VAULT=travel && source ~/.secrets/LabProvision`; UI at
  `http://127.0.0.1:8200/ui` with dockarr's admin token. Read-only by convention.

## Loading Tokens

```bash
export VAULT_ADDR=https://vault.example.com

# Service deployments — readonly token (deploy agents)
export VAULT_TOKEN=$(grep ^TOKEN ~/.secrets/vault-secrets/dockarr-vault-service-token.txt | cut -d= -f2)
./svc-manage.sh -i inventory/hosts/dockarr.yml redis deploy

# Import / write secrets — importer token (import agents)
export VAULT_TOKEN=$(grep ^TOKEN ~/.secrets/vault-secrets/dockarr-vault-importer-token.txt | cut -d= -f2)
LAB_SECRETS=~/.secrets/LabSecrets.yml ./svc-manage.sh -i inventory/hosts/dockarr.yml hashivault import

# Ad-hoc operator work — admin token (human only)
export VAULT_TOKEN=$(grep ^TOKEN ~/.secrets/vault-secrets/dockarr-vault-admin-token.txt | cut -d= -f2)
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

### `kv/infrastructure/` — human-managed, imported from LabSecrets.yml

Written by the `import` task. Mirrors the 3-level structure of `~/.secrets/LabSecrets.yml`:

```
kv/infrastructure/dockarr/redis      → {password: ...}
kv/infrastructure/dockarr/grafana    → {admin_user: ..., admin_password: ...}
kv/infrastructure/mylab/anthropic    → {api_key: ...}
kv/infrastructure/mylab/linode       → {token: ...}
kv/infrastructure/matrix-web/synapse/bots/card-capture → {password: ...}
```

LabSecrets.yml structure → Vault path: `<host>: <service>: <key>: value` maps to
`kv/infrastructure/<host>/<service>` with each key as a field.

### `kv/runtime/` — machine-generated, written by Ansible configure tasks

Written by role configure tasks (rustfs, mongodb) after service deploy. Never
imported from LabSecrets — these are credentials Ansible generates or reads
from the running service:

```text
kv/runtime/bot-test/card-capture/mongodb → {uri: ...}
kv/runtime/bot-test/card-capture/rustfs  → {access_key: ..., secret_key: ...}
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
./svc-manage.sh -i inventory/hosts/dockarr.yml hashivault <your_task>
```

No changes to `main.yml`, `svc-manage.sh`, or any other file required.
Examples of tasks that fit this pattern: `token_status`, `rotate_read_token`, `verify_token` —
any operational, diagnostic, or maintenance action that isn't a state change.

## Vault Topology

| Host | Role | Status |
|------|------|--------|
| dockarr | Primary | Live |
| truenas (`vault-true`) | Restore-test target (recovery, not failover); stopped + empty between tests | Tested 2026-12-03 |
| jackbook15 (`vault-travel`) | Read-only travel copy on the MacBook, refreshed by backup → restore | Tested 2026-12-04 |
| firefly/podma | Podman/RHEL effort | Deferred |
