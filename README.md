# solti-docker

Ansible collection for managing Docker Compose services using the SOLTI state-machine pattern.

Refactored from [lab-docker-stack](https://github.com/jackaltx/true-lab-docker-stack) to eliminate
configuration drift across multiple hosts via Ansible push-configuration.

## Quick Start

```bash
# Install dependencies
ansible-galaxy collection install -r requirements.yml

# Deploy redis to dockarr
./manage-svc.sh redis prepare
./manage-svc.sh redis deploy
./svc-exec.sh redis verify
```

## Supported Services

- `redis` — Redis cache + redis-commander + redis-insight

## Hosts

- **dockarr** — Debian Linux VM (`~/Docker/`)
- **truenas** — TrueNAS SCALE (`/mnt/zpool/Docker/`, apps user 568)

See [CLAUDE.md](CLAUDE.md) for architecture details.

## Volume Ownership — Know Your Image

Not all Docker images handle bind-mount ownership the same way. Before adding a
new service, identify which category the image falls into:

| Category | Examples | Behavior | What `_base/prepare` does |
|----------|----------|----------|--------------------------|
| **LinuxServer.io** | jellyfin, obsidian | Accepts `PUID`/`PGID` env vars, chowns at startup | Creates dirs; `user: service_puid:service_pgid` in compose handles the rest |
| **Entrypoint-chown** | traefik, mongodb, redis | Starts as root, chowns mounts, drops privileges | Creates dirs with no ownership set — image fixes it on first start |
| **Assumes ownership** | grafana (472), rustfs (10001) | Starts directly as a fixed non-root uid, no chown | Creates dirs, then role `prepare.yml` must `chown` to the image's uid before compose up |

**How to identify the category**: check the image's Dockerfile `USER` directive
and entrypoint script. If it switches from root to a fixed uid without chowning
first, it's in the "assumes ownership" category.

**Symptom of getting it wrong**: container crash-loops immediately with
`ExitCode: 1` and permission errors in `docker logs <service>`.

**Fix pattern for "assumes ownership" images**: add a `chown -R <uid>:<gid>`
task to the role's `prepare.yml` after including `_base/tasks/prepare.yml`.
See [roles/grafana/README.md](roles/grafana/README.md) and
[roles/rustfs/README.md](roles/rustfs/README.md) for examples.
