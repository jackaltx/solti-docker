# redis role

Deploys Redis with two optional UI companions — redis-commander and redis-insight — via Docker Compose
with Traefik integration. The Redis port is bound to the host for services outside the Docker network.

## Lifecycle

```bash
# First time — create directories (one-time per host)
./svc-manage.sh -i inventory/dockarr.yml redis prepare

# Deploy (password pulled from Vault automatically)
export VAULT_TOKEN=$(grep ^TOKEN ~/.secrets/vault-secrets/dockarr-vault-service-token.txt | cut -d= -f2)
export VAULT_ADDR=https://vault.example.com
./svc-manage.sh -i inventory/dockarr.yml redis deploy

# Verify — container running + redis-cli ping
./svc-manage.sh -i inventory/dockarr.yml redis verify

# Remove (preserves Stacks/ data)
./svc-manage.sh -i inventory/dockarr.yml redis remove

# Remove including all data
DELETE_DATA=true ./svc-manage.sh -i inventory/dockarr.yml redis remove
```

## Access

| Endpoint | URL | Notes |
|----------|-----|-------|
| Redis | `{{ redis_host_address }}:{{ redis_host_port }}` | Direct TCP, host-bound |
| redis-commander | `https://redis.{{ domain }}` | Web UI via Traefik |
| redis-insight | `https://redis-insight.{{ domain }}` | Web UI via Traefik |

Connect with redis-cli:

```bash
redis-cli -h 127.0.0.1 -p 6379 -a <password> ping
# or from inside Docker network:
docker exec redis redis-cli -a <password> ping
```

## Credentials

Pulled from HashiVault at deploy time via `group_vars/redis_svc.yml`.
Vault path: `kv/hosts/<inventory_hostname>/redis` → `password`.

Requires `VAULT_TOKEN` (service/readonly token) and `VAULT_ADDR` in the shell before deploy.
To load credentials into Vault, use the importer token and run `hashivault import`.

## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `redis_version` | `latest` | Redis image tag |
| `redis_freeze` | `false` | Skip image pull on deploy |
| `redis_host_address` | `127.0.0.1` | Host IP to bind Redis port on |
| `redis_host_port` | `6379` | Host port for Redis |
| `redis_enable_commander` | `true` | Deploy redis-commander UI |
| `redis_enable_insight` | `true` | Deploy redis-insight UI |
| `redis_host` | `redis` | Traefik subdomain for redis-commander |
| `redis_insight_host` | `redis-insight` | Traefik subdomain for redis-insight |
| `redis_password` | Vault | Auth password (empty = no auth) |

To expose on a specific host IP (e.g. for services on other VLANs):

```yaml
# inventory/dockarr.yml — under the host entry
redis_host_address: "192.168.x.x"
```

To disable the UIs:

```yaml
redis_enable_commander: false
redis_enable_insight: false
```

## Known Gotchas

**`$` and `&` in passwords**: Docker Compose interpolates `$` in `command:` and `environment:` blocks.
The compose template escapes passwords with `replace('$', '$$')`. The `command:` block uses list form
(exec form, no shell) to avoid `&` being interpreted as a shell background operator — both fixes are
already in place in the template.

**Password in `env_file`**: Values in `env_file:` are NOT interpolated by Docker Compose — no escaping
needed there and none is applied.
