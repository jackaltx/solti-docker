# solti-docker

Ansible collection for managing Docker Compose services using the SOLTI state-machine pattern.

Refactored from [lab-docker-stack](https://github.com/jackaltx/true-lab-docker-stack) to eliminate
configuration drift across multiple hosts via Ansible push-configuration. Each service is a role;
Ansible templates `compose.yaml` and secrets with literal paths, then runs `docker compose up`.

## Quick Start

```bash
# Python venv with ansible-core + hvac (Vault lookups); svc-manage.sh refuses to run without
# an active venv (SOLTI_ALLOW_NO_VENV=true to override). In the solti workspace use the shared
# one: source ../solti-venv/bin/activate
python3 -m venv solti-venv && source solti-venv/bin/activate
pip install ansible-core hvac

# Install dependencies
ansible-galaxy collection install -r requirements.yml

# Inventory: copy the example, or point at a private inventory (see below)
cp inventory/_example.yml inventory/hosts/myhost.yml

# Lifecycle for one service on one host
./svc-manage.sh -i inventory/hosts/myhost.yml -h myhost redis prepare   # dirs (one-time)
./svc-manage.sh -i inventory/hosts/myhost.yml -h myhost redis deploy    # template + compose up
./svc-manage.sh -i inventory/hosts/myhost.yml -h myhost redis verify    # health checks
./svc-manage.sh -i inventory/hosts/myhost.yml -h myhost redis remove    # DELETE_DATA=true to drop data
```

`svc-manage.sh` has two kinds of commands:

- **State commands** (`prepare`, `deploy`, `remove`) go through the role's `main.yml`.
- **Task commands** run any `roles/<svc>/tasks/<name>.yml` directly: `verify`, `backup`, `restore`,
  `rotate_token`, ... Adding an operational task means dropping a file in `tasks/`.

Run `./svc-manage.sh` with no arguments for the full usage and service list.
`manage-svc-OLD.sh` and `svc-exec-OLD.sh` are the superseded scripts, kept for reference.

## Services

One role per service in [roles/](roles/):

| Area | Roles |
| --- | --- |
| Ingress | `traefik` (creates the `backend_storage` / `backend_media` networks; deploy first) |
| Secrets | `hashivault` (deploy → initialize → unseal → configure; backup / restore / verify_restore) |
| Data | `redis`, `mongodb`, `minio`, `rustfs` |
| Dev tools | `gitea`, `cyberchef`, `it-tools`, `obsidian` |
| Ops / dashboards | `grafana`, `dozzle`, `dockhand`, `arcane`, `homarr` |
| Media | `jellyfin`, `arr-stack`, `vpn-torrent` |
| Other | `conduit`, `freshrss`, `ladder` |

`_base` holds the shared prepare / secrets / compose-deploy tasks every role includes.
Roles with a `README.md` document their variables, credentials and gotchas
(`hashivault` is the most detailed).

## Inventory and Hosts

The public repo ships only examples: `inventory/_example.yml` and `inventory/group_vars/*.example`.
Real hosts live in a private inventory mounted at `inventory/hosts` (gitignored), so the lab
topology never lands in this repo. Host types the collection supports:

| Host type | Key inventory vars |
| --- | --- |
| Linux VM, deploy user owns the Docker root | `install_root: ~/Docker` (default) |
| NAS where an apps user owns the Docker root (e.g. TrueNAS SCALE, uid 568) | `install_root_owner/group: "568"`, `docker_become: true` |
| macOS + OrbStack (dev laptop) | `docker_host_macos: true`, `ansible_become: false`, `install_root: /Users/<you>/Docker`, `install_root_group: staff` |

Several inventory names can point at one machine (same `ansible_host`). That gives a service its
own identity, such as a travel Vault clone running alongside a laptop's dev services.

## Ingress (`docker_ingress`)

Set per host; each converted role derives `<svc>_ingress`, `<svc>_port` and `<svc>_publish` from it.

| Value | Compose output | Reachable at |
| --- | --- | --- |
| `traefik` (default) | `backend_storage` network + Traefik labels, Let's Encrypt | `https://<svc_host>.<domain>` |
| `orbstack` | `dev.orbstack.domains` / `http-port` labels, no network | `http://<svc_host>.local` (the Mac only) |
| `ports` | `ports: 127.0.0.1:<port>:<port>`, no network | `http://127.0.0.1:<port>` (that host only) |

Converted so far: `cyberchef`, `it-tools`, `hashivault`. Other roles still assume Traefik; convert
each when it first lands on a non-Traefik host.

## Volume Ownership — Know Your Image

Not all Docker images handle bind-mount ownership the same way. Before adding a
new service, identify which category the image falls into:

| Category | Examples | Behavior | What `_base/prepare` does |
| --- | --- | --- | --- |
| **LinuxServer.io** | jellyfin, obsidian | Accepts `PUID`/`PGID` env vars, chowns at startup | Creates dirs; `user: service_puid:service_pgid` in compose handles the rest |
| **Entrypoint-chown** | traefik, mongodb, redis | Starts as root, chowns mounts, drops privileges | Creates dirs with no ownership set — image fixes it on first start |
| **Assumes ownership** | grafana (472), rustfs (10001), hashivault (100) | Starts directly as a fixed non-root uid, no chown | Creates dirs, then the role's `prerequisites.yml` must `chown` to the image's uid before compose up |

**How to identify the category**: check the image's Dockerfile `USER` directive
and entrypoint script. If it switches from root to a fixed uid without chowning
first, it's in the "assumes ownership" category.

**Symptom of getting it wrong**: container crash-loops immediately with
`ExitCode: 1` and permission errors in `docker logs <service>`.

**Fix pattern for "assumes ownership" images**: add a `chown -R <uid>:<gid>`
task (`become: true`) to the role's `prerequisites.yml`, which runs on every deploy (so it also
fixes data dropped in by a migration). On macOS hosts the chown is skipped; OrbStack's file
sharing lets the container write regardless.
See [roles/grafana/README.md](roles/grafana/README.md) and
[roles/rustfs/README.md](roles/rustfs/README.md) for examples.
