# gitea role

Deploys Gitea (self-hosted Git service) via Docker Compose with Traefik reverse proxy.
Includes backup, restore, and migration tasks.

## Quick Start

```bash
# Deploy
export GITEA_ADMIN_USER=jackaltx
export GITEA_ADMIN_EMAIL=admin@example.com
export GITEA_ADMIN_PASSWD='yourpassword'
./svc-manage.sh -i inventory/hosts/<host>.yml gitea deploy

# Verify
./svc-manage.sh -i inventory/hosts/<host>.yml gitea verify

# Backup
./svc-manage.sh -i inventory/hosts/<host>.yml gitea backup

# Migrate backup to another host (zip must already be on target host)
./svc-manage.sh -i inventory/hosts/<host>.yml gitea migrate

# Remove (keep data)
./svc-manage.sh -i inventory/hosts/<host>.yml gitea remove

# Remove including data
DELETE_DATA=true ./svc-manage.sh -i inventory/hosts/<host>.yml -y gitea remove
```

## Inventory Requirements

Each host entry needs:

```yaml
gitea_host: "gitea"          # subdomain prefix — full DNS: gitea.yourdomain.com
gitea_bind_ip: "192.168.x.x" # IP for SSH port binding
gitea_ssh_port: "2222"        # external SSH port
```

And the service group must be uncommented:

```yaml
gitea_svc:
  hosts:
    yourhostname:
```

## Admin User Initialization

**The official `gitea/gitea` image has no env var mechanism for creating the initial admin.**
`GITEA__admin__DEFAULT_ADMIN_*` env vars do not exist — they are silently ignored.
Only the Bitnami image supports admin creation via env vars.

This role handles it via `bootstrap_admin.yml` which runs `gitea admin user create`
via `docker exec` after the container is healthy. It is idempotent — skipped if the
user already exists.

Credentials are read from shell env vars at deploy time:

```bash
export GITEA_ADMIN_USER=jackaltx
export GITEA_ADMIN_EMAIL=admin@example.com
export GITEA_ADMIN_PASSWD='yourpassword'
```

Passwords containing `$` are safe — credentials go through `env_file:` not the
compose `environment:` block. Docker Compose does not interpolate `$` in env_file values.

## Backup

`backup.yml` uses `gitea dump` which produces a self-contained zip:

```
gitea-YYYY-MM-DD-HHMM.zip
├── app.ini          # config snapshot
├── gitea-db.sql     # database dump
├── data/            # attachments, avatars, packages, etc.
│   ├── gitea.db     # SQLite database (live file)
│   ├── packages/    # content-addressable blob store (hash-bucketed)
│   └── conf/        # config dir
└── repos/           # all git repositories
```

Backups land at `{install_root}/Backups/gitea/` and are retained for 14 days by default.

On TrueNAS (`docker_become: true`), the zip is created as root by `docker cp`.
The role chowns it to `ansible_user` immediately after — without this it would be
unreadable/undeletable by the ansible user.

## Restore vs Migrate

These are different operations — do not confuse them.

### Restore (same host, disaster recovery)

- Same domain, same paths, same SSH host keys
- Extracts everything including `conf/` and `data/ssh/`
- DB is valid as-is — no schema migration needed
- Use case: "I lost data, put it back"

```bash
./svc-manage.sh -i inventory/hosts/<host>.yml gitea restore
# or a specific file:
./svc-manage.sh -i inventory/hosts/<host>.yml gitea restore \
  -e gitea_restore_file=/path/to/gitea-DATE.zip
```

### Migrate (different host, different config)

- Different domain, different paths, different SSH host keys
- Skips `conf/` — keeps the target host's own `app.ini`
- Skips `data/ssh/` — keeps the target host's SSH host keys
- Runs `gitea migrate` after extraction to apply schema differences
- Use case: "I'm moving to a new server"

```bash
# 1. Backup on source host
./svc-manage.sh -i inventory/hosts/<host>.yml gitea backup

# 2. Copy zip to target host manually (scp, rsync, etc.)
#    Default location: {install_root}/Backups/gitea/

# 3. Run migrate on target host
./svc-manage.sh -i inventory/hosts/<host>.yml gitea migrate
```

**The zip must already be on the target host.** The migrate task does not transfer files.

### Package blobs

Gitea stores package registry files in a content-addressable blob store under
`data/packages/`. The directory names are the first two hex chars of the blob's
SHA256 hash. The database holds the mapping from package name/version to blob hash.
Both the `packages/` directory and the database must move together for packages to
work after a migration — this is handled correctly by both restore and migrate tasks.

## Version Mismatch

`gitea dump` records the database schema migration version. If the target host runs
an older Gitea image than the source, the container will crash-loop on startup with:

```
Migration Error: Your database (migration version: 343) is for a newer Gitea,
you can not use the newer database for this old Gitea release (331).
```

Fix: pull the latest image on the target host before migrating.

```bash
ssh <host> "docker pull gitea/gitea:latest"
# then redeploy or restart
```

Both hosts should be on the same image tag before attempting a migration.

## Health Check Notes

Port 3000 is not exposed to the Docker host — it is only reachable via Traefik.
Health checks must use `docker exec` from inside the container, not the `uri` module
from the Ansible controller:

```yaml
# correct
ansible.builtin.command:
  cmd: docker exec gitea wget -qO- http://localhost:3000/api/healthz

# wrong — connection refused from controller
ansible.builtin.uri:
  url: "http://{{ ansible_host }}:3000/api/healthz"
```

## Remove Flags

Two env vars control what `remove` deletes beyond the container and compose file:

```bash
# Remove container + compose.yaml + secrets file (data preserved)
./svc-manage.sh -i inventory/hosts/<host>.yml -y gitea remove

# Also delete Stacks/gitea/ (all runtime data — irreversible)
DELETE_DATA=true ./svc-manage.sh -i inventory/hosts/<host>.yml -y gitea remove

# Also remove the pulled Docker image
DELETE_IMAGES=true ./svc-manage.sh -i inventory/hosts/<host>.yml -y gitea remove

# Both together
DELETE_DATA=true DELETE_IMAGES=true ./svc-manage.sh -i inventory/hosts/<host>.yml -y gitea remove
```

`DELETE_DATA` and `DELETE_IMAGES` must be exported or prefixed on the command — they are
read by the Ansible controller via `lookup('env', ...)` at task execution time.

## Backup Directory

Backups are written to and read from `{install_root}/Backups/gitea/` by default:

| Host | Path |
|------|------|
| regular host | `~/Docker/Backups/gitea/` (`<install_root>/Backups/gitea`) |
| TrueNAS | `<install_root>/Backups/gitea/` under the pool, e.g. `/mnt/<pool>/Docker/Backups/gitea/` |

Override with `-e gitea_backup_dir=/your/path` if needed.

Both `restore.yml` and `migrate.yml` auto-select the **newest** `gitea-*.zip` in this
directory. To use a specific file pass `-e gitea_restore_file=` or `-e gitea_migrate_file=`.

## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `gitea_host` | `gitea` | Subdomain prefix |
| `gitea_bind_ip` | `127.0.0.1` | IP for SSH port binding |
| `gitea_ssh_port` | `2222` | External SSH port |
| `gitea_image` | `gitea/gitea:latest` | Docker image |
| `gitea_admin_user` | `$GITEA_ADMIN_USER` | Admin username |
| `gitea_admin_email` | `$GITEA_ADMIN_EMAIL` | Admin email |
| `gitea_admin_password` | `$GITEA_ADMIN_PASSWD` | Admin password |
| `gitea_backup_dir` | `{install_root}/Backups/gitea` | Backup/restore search path |
| `gitea_backup_retain_days` | `14` | Days to keep backups |
| `gitea_restore_file` | newest zip in backup_dir | Specific zip for restore |
| `gitea_migrate_file` | newest zip in backup_dir | Specific zip for migrate |
| `DELETE_DATA` | `false` | Shell env — also delete Stacks dir on remove |
| `DELETE_IMAGES` | `false` | Shell env — also remove Docker image on remove |
