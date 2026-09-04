# rustfs role

Deploys RustFS (S3-compatible object storage) via Docker Compose with Traefik integration.
API port is optionally exposed on the host for direct S3 access. Console is Traefik-only (HTTPS).

## Lifecycle

```bash
# First time — create directories (one-time per host)
./svc-manage.sh -i inventory/dockarr.yml rustfs prepare

# Deploy (credentials pulled from Vault automatically)
export VAULT_TOKEN=$(grep ^TOKEN ~/.secrets/vault-secrets/dockarr-vault-service-token.txt | cut -d= -f2)
export VAULT_ADDR=https://vault.example.com
./svc-manage.sh -i inventory/dockarr.yml rustfs deploy

# Verify — container running + API health check
./svc-manage.sh -i inventory/dockarr.yml rustfs verify

# Remove (preserves Stacks/ data)
./svc-manage.sh -i inventory/dockarr.yml rustfs remove

# Remove including all stored objects
DELETE_DATA=true ./svc-manage.sh -i inventory/dockarr.yml rustfs remove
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

Pulled from HashiVault at deploy time via `group_vars/rustfs_svc.yml`.
Vault path: `kv/hosts/<inventory_hostname>/rustfs` → `access_key`, `secret_key`.

Requires `VAULT_TOKEN` (service/readonly token) and `VAULT_ADDR` in the shell before deploy.
To load credentials into Vault, use the importer token and run `hashivault import`.

## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `rustfs_version` | `latest` | Image tag |
| `rustfs_freeze` | `false` | Skip image pull on deploy |
| `rustfs_api_host` | `rustfs` | Traefik subdomain for S3 API |
| `rustfs_console_host` | `rustfs-console` | Traefik subdomain for web console |
| `rustfs_host_address` | `127.0.0.1` | Host IP for direct S3 port binding |
| `rustfs_host_port` | `9000` | Host port for S3 API |
| `rustfs_access_key` | Vault | S3 access key |
| `rustfs_secret_key` | Vault | S3 secret key |

To expose on the host network (for services outside Docker):

```yaml
# inventory/dockarr.yml — under the host entry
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
