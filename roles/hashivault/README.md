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
./svc-manage.sh -i inventory/dockarr.yml hashivault deploy

# 2. Initialize (one-time — generates unseal keys and root token)
./svc-manage.sh -i inventory/dockarr.yml hashivault initialize
#   → writes ~/.secrets/vault-secrets/dockarr-vault-keys.json
#   → writes ~/.secrets/vault-secrets/dockarr-vault-admin-credentials.txt

# 3. Unseal (required after every container restart)
./svc-manage.sh -i inventory/dockarr.yml hashivault unseal

# 4. Configure (KV engine, policies, auth methods — run once after initialize)
VAULT_ADMIN_PASSWORD=yourpassword ./svc-manage.sh -i inventory/dockarr.yml hashivault configure
```

### Token Management

```bash
# 5. Create/rotate service (readonly) token — 90d TTL default
./svc-manage.sh -i inventory/dockarr.yml hashivault rotate_read_token
./svc-manage.sh -i inventory/dockarr.yml hashivault rotate_read_token -e vault_service_token_ttl=4320h

# 6. Create/rotate importer token (agent write access to kv/hosts/*) — 30d TTL default
./svc-manage.sh -i inventory/dockarr.yml hashivault rotate_importer_token
./svc-manage.sh -i inventory/dockarr.yml hashivault rotate_importer_token -e vault_importer_token_ttl=168h

# 7. Create/rotate admin token (human only — full access) — 30d TTL default
./svc-manage.sh -i inventory/dockarr.yml hashivault rotate_admin_token
./svc-manage.sh -i inventory/dockarr.yml hashivault rotate_admin_token -e vault_admin_token_ttl=168h

# Check token state (no confirmation prompt, read-only)
./svc-manage.sh -i inventory/dockarr.yml hashivault token_status

# Verify token permissions behaviorally (canary write/read/deny test)
./svc-manage.sh -i inventory/dockarr.yml hashivault verify_token
```

Rotation revokes the previous token by accessor before issuing a new one. First run
(no file exists) skips revocation and just creates. Token files store both `TOKEN=` and
`ACCESSOR=` so rotation is safe even if you lose track of the old value.

### Secret Import

```bash
# 8. Import secrets (uses importer token — scoped write to kv/hosts/*)
export VAULT_TOKEN=$(grep ^TOKEN ~/.secrets/vault-secrets/dockarr-vault-importer-token.txt | cut -d= -f2)
export VAULT_ADDR=https://vault.example.com
LAB_SECRETS=~/.secrets/LabSecrets.yml ./svc-manage.sh -i inventory/dockarr.yml hashivault import

# Overwrite existing secrets
VAULT_OVERWRITE=true LAB_SECRETS=~/.secrets/LabSecrets.yml \
  ./svc-manage.sh -i inventory/dockarr.yml hashivault import

# Import a specific file
./svc-manage.sh -i inventory/dockarr.yml hashivault import -e vault_import_file=~/.secrets/staging.yml
```

### Verification

```bash
# Health check + KV round-trip test (uses root token from keys file)
./svc-manage.sh -i inventory/dockarr.yml hashivault verify
```

## Loading Tokens

```bash
export VAULT_ADDR=https://vault.example.com

# Service deployments — readonly token (deploy agents)
export VAULT_TOKEN=$(grep ^TOKEN ~/.secrets/vault-secrets/dockarr-vault-service-token.txt | cut -d= -f2)
./svc-manage.sh -i inventory/dockarr.yml redis deploy

# Import / write secrets — importer token (import agents)
export VAULT_TOKEN=$(grep ^TOKEN ~/.secrets/vault-secrets/dockarr-vault-importer-token.txt | cut -d= -f2)
LAB_SECRETS=~/.secrets/LabSecrets.yml ./svc-manage.sh -i inventory/dockarr.yml hashivault import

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
| `~/.secrets/vault-secrets/<host>-vault-keys.json` | Unseal keys + root token |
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
| truenas | HA failover | Future sprint |
| firefly/podma | Podman/RHEL effort | Deferred |
