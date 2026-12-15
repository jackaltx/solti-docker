# solti-docker

Ansible collection for managing Docker Compose services using the SOLTI state-machine pattern.

Each service is a role: Ansible templates its `compose.yaml` and secrets file with literal paths,
then runs `docker compose up`. Every role has the same lifecycle (prepare, deploy, verify, remove)
and most add backup and restore. Built to end configuration drift between Docker hosts.

## Install from Galaxy

```bash
ansible-galaxy collection install jackaltx.solti_docker
```

```yaml
- hosts: docker_hosts
  roles:
    - role: jackaltx.solti_docker.traefik     # first: creates the shared networks
    - role: jackaltx.solti_docker.redis
  tasks:
    - name: Verify redis
      ansible.builtin.include_role:
        name: jackaltx.solti_docker.redis
        tasks_from: verify.yml
```

`playbooks/prepare-docker-host.yml` (Docker CE, compose and buildx on Debian/Ubuntu, the deploy
user in the `docker` group) ships with the collection:

```bash
ansible-playbook -K -i <inventory> --limit <host> \
  ~/.ansible/collections/ansible_collections/jackaltx/solti_docker/playbooks/prepare-docker-host.yml
```

The rest of this README covers working from a clone of the repo with `svc-manage.sh`.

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

## Services

One role per service in [roles/](roles/). The Galaxy package ships the roles the molecule
tests cover, plus `_base` and `traefik`:

| Area | Roles in the package |
| --- | --- |
| Ingress | `traefik` (creates the `backend_storage` / `backend_media` networks; deploy first) |
| Secrets | `hashivault` (deploy → initialize → unseal → configure; backup / restore / verify_restore) |
| Data | `redis`, `mongodb`, `rustfs` |
| Dev tools | `gitea`, `cyberchef`, `it_tools` (service `it-tools`) |
| Ops | `grafana`, `dozzle` |
| Other | `freshrss`, `ladder` |

In the repo only (not tested, not packaged): `arcane`, `arr-stack`, `conduit`, `dockhand`,
`homarr`, `jellyfin`, `minio`, `obsidian`, `vpn-torrent`.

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

Converted so far: `cyberchef`, `it_tools`, `hashivault`. Other roles still assume Traefik; convert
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

## Testing

`molecule/proxmox-clone` tests the packaged roles on a fresh Debian 12 or 13 VM per run: a linked
clone of the latest template on a Proxmox node, prepared with `prepare-docker-host.yml`, destroyed
afterwards. Services are reached by published ports (`docker_ingress: ports`), so no Traefik or DNS.

```bash
./run-proxmox-tests.sh                    # Debian 12, all tested services
./run-proxmox-tests.sh -d debian13 -s redis,gitea
```

Clone slots (node, VMID, IP, size) come from a private file named by `CLONE_SLOTS_FILE`; see
`molecule/proxmox-clone/clone-slots.example.yml`. Each service's result is written as a run record
(`verify_output/runs/<run_id>/<platform>.json`) and, when `OBSIDIAN_VAULT` is set, as Obsidian
notes. `VERIFY_FAIL_SERVICE=<svc>` injects a failure to test that path.

