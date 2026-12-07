# redis role

Deploys Redis with two optional UI companions — redis-commander and redis-insight — via Docker Compose
with Traefik integration. The Redis port is bound to the host for services outside the Docker network.

## Lifecycle

```bash
# Source Vault credentials first (required for all commands)
source ~/.secrets/LabProvision

# First time — create directories (one-time per host)
./svc-manage.sh -i inventory/hosts/dockarr.yml redis prepare

# Deploy (password pulled from Vault automatically)
./svc-manage.sh -i inventory/hosts/dockarr.yml redis deploy

# Verify — container running + redis-cli ping
./svc-manage.sh -i inventory/hosts/dockarr.yml redis verify

# Backup — SAVE + copy dump.rdb to Backups/redis/ + fetch to controller
./svc-manage.sh -i inventory/hosts/dockarr.yml redis backup

# Restore — stop container, replace dump.rdb from latest controller backup, start
./svc-manage.sh -i inventory/hosts/dockarr.yml redis restore
# Restore from a specific backup file:
./svc-manage.sh -i inventory/hosts/dockarr.yml redis restore \
    -e redis_restore_file=~/.solti-docker/backups/redis/redis-dockarr-2026-09-05-1326.rdb

# Verify backup — DESTRUCTIVE roundtrip test (FLUSHALL then restore)
# Safe to run on instances with no live data; wipes and restores everything.
./svc-manage.sh -i inventory/hosts/dockarr.yml redis verify_backup

# Remove (preserves Stacks/ data)
./svc-manage.sh -i inventory/hosts/dockarr.yml redis remove

# Remove including all data
DELETE_DATA=true ./svc-manage.sh -i inventory/hosts/dockarr.yml redis remove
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
| `redis_backup_dir` | `{install_root}/Backups/redis` | Backup destination on host |
| `redis_backup_local_dir` | `~/.solti-docker/backups/redis` | Backup destination on controller |
| `redis_backup_retain_days` | `30` | Days of backups to keep before pruning |

To expose on a specific host IP (e.g. for services on other VLANs):

```yaml
# inventory/hosts/dockarr.yml — under the host entry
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

**Backup ownership on TrueNAS**: `docker cp` and `become: true` create files owned by root/568.
The backup dir and files are chowned to `ansible_user` (svcadmin on TrueNAS) so the `fetch` module
can read them — `fetch` does not support `become`.

**`verify_backup` is destructive**: It runs `FLUSHALL SYNC` on the live instance. Safe on instances
with no live data (fresh Redis, bot-test). Do not run against a Redis instance holding data you
haven't separately backed up. The task includes a 5-second abort window and explicit log output
at the FLUSHALL step.
