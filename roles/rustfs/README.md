# rustfs role

Deploys RustFS (S3-compatible object storage) via Docker Compose with Traefik integration.
API port is optionally exposed on the host for direct S3 access. Console is Traefik-only (HTTPS).

## Lifecycle

```bash
# Source Vault credentials first (required for all commands)
source ~/.secrets/LabProvision

# First time — create directories (one-time per host)
./svc-manage.sh -i inventory/hosts/dockarr.yml rustfs prepare

# Deploy (root credentials pulled from Vault automatically)
./svc-manage.sh -i inventory/hosts/dockarr.yml rustfs deploy

# Verify — container running + API health check
./svc-manage.sh -i inventory/hosts/dockarr.yml rustfs verify

# Configure per-bot IAM users + scoped bucket policies (requires write token)
export VAULT_WRITE_TOKEN=$(grep '^TOKEN=' ~/.secrets/vault-secrets/dockarr-vault-importer-token.txt | cut -d= -f2)
./svc-manage.sh -i inventory/hosts/bot-test.yml rustfs configure

# Remove (preserves Stacks/ data)
./svc-manage.sh -i inventory/hosts/dockarr.yml rustfs remove

# Remove including all stored objects
DELETE_DATA=true ./svc-manage.sh -i inventory/hosts/dockarr.yml rustfs remove
```

## Access

| Endpoint | URL | Notes |
|----------|-----|-------|
| S3 API | `https://rustfs.{{ domain }}` | For client tools (mc, boto3, etc.) |
| Web console | `https://rustfs-console.{{ domain }}` | Browser UI via Traefik |
| Host direct | `{{ rustfs_host_address }}:{{ rustfs_host_port }}` | Docker-internal services |

Configure the `mc` CLI client:

```bash
mc alias set dockarr https://rustfs.example.com <access_key> <secret_key>
mc ls dockarr/
```

## Credentials

**Root credentials** (deploy/verify) — pulled from Vault at deploy time via `group_vars/rustfs_svc.yml`.
Vault path: `kv/hosts/<inventory_hostname>/rustfs` → `access_key`, `secret_key`.
Requires `VAULT_TOKEN` (readonly) + `VAULT_ADDR` — both set by `source ~/.secrets/LabProvision`.

**Per-bot IAM credentials** (configure) — written to Vault by `configure.yml`.
Vault paths: `kv/hosts/<inventory_hostname>/<bot-name>/rustfs` → `access_key`, `secret_key`.
Bot identity is the key, service is the leaf — makes adding/removing a bot a single subtree operation.
Future: bot-name becomes a Matrix room ID when per-room instances are deployed.
Writing requires a token with KV write permission — set `VAULT_WRITE_TOKEN` before running configure:

```bash
export VAULT_WRITE_TOKEN=$(grep '^TOKEN=' ~/.secrets/vault-secrets/dockarr-vault-importer-token.txt | cut -d= -f2)
```

If `VAULT_WRITE_TOKEN` is not set, the task falls back to `VAULT_TOKEN` (which will 403 on write).

## IAM Users

`configure.yml` creates one IAM user per bot, driven by `rustfs_iam_users` in `group_vars/rustfs_svc.yml`:

| Bot | IAM user | Bucket | Policy |
|-----|----------|--------|--------|
| card-capture-bot | `card-capture` | `card-capture` | `solti-card-capture` |
| salty-bot | `salty` | `salty-captures` | `solti-salty` |
| brain-output | `brain-output` | `brain-output` | `solti-brain-output` |

Each policy is scoped to its bucket only (`s3:*` on `arn:aws:s3:::bucket` + `arn:aws:s3:::bucket/*`).
Idempotent: reads Vault first — only generates new credentials if the path doesn't exist.
Re-running after a rustfs wipe will reuse existing Vault credentials and re-apply them.

## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `rustfs_version` | `latest` | Image tag |
| `rustfs_freeze` | `false` | Skip image pull on deploy |
| `rustfs_api_host` | `rustfs` | Traefik subdomain for S3 API |
| `rustfs_console_host` | `rustfs-console` | Traefik subdomain for web console |
| `rustfs_host_address` | `127.0.0.1` | Host IP for direct S3 port binding |
| `rustfs_host_port` | `9000` | Host port for S3 API |
| `rustfs_access_key` | Vault | Root S3 access key |
| `rustfs_secret_key` | Vault | Root S3 secret key |
| `rustfs_iam_users` | `[]` | List of `{name, bucket}` for per-bot IAM users |
| `rustfs_no_log` | `mylab_nolog\|true` | Suppress credential output in logs |

To expose on the host network (for services outside Docker):

```yaml
# inventory/hosts/dockarr.yml — under the host entry
rustfs_host_address: "192.168.x.x"
```

## Known Gotchas

**uid 10001**: RustFS runs as uid 10001 and does not chown bind-mount directories at startup.
`prerequisites.yml` runs on every deploy and chowns `Stacks/rustfs/` to 10001. If the container
was ever started manually, data dirs may be root-owned — fix with:
`sudo chown -R 10001:10001 ~/Docker/Stacks/rustfs/`

**403 is healthy**: RustFS requires auth on all endpoints including health checks.
The verify task accepts `http_code in [200, 403]` — 403 means the server is up.

**Log directory**: Set to `/data/logs` in the compose template — the default `/logs` is
read-only for uid 10001 inside the container.

**`configure` requires `VAULT_WRITE_TOKEN`**: The readonly `VAULT_TOKEN` from `LabProvision`
only has `list` + `read` on KV paths. Writing new bot credentials requires the admin token.
Export `VAULT_WRITE_TOKEN` before running configure — the task falls back to `VAULT_TOKEN`
silently, which will 403 on the Vault write step.

**TrueNAS `mc` conflict**: TrueNAS has `/usr/bin/mc` (Midnight Commander). The configure
task downloads the MinIO `mc` binary as `/tmp/minio-mc-<host>` to avoid the name clash
and removes it on completion.

**`mc` is MinIO-compatible**: rustfs speaks the MinIO S3 + admin API. The MinIO `mc` client
works against rustfs identically to a MinIO server — no rustfs-specific CLI exists.
