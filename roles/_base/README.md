# _base

Shared task files that every service role in this collection includes. Not applied on its own.

| Task file | Does |
| --- | --- |
| `prepare.yml` | creates `Projects/<service>`, `Stacks/<service>` (and its subdirectories) and `Secrets/`; repairs ownership of the shared `Projects/` and `Stacks/` |
| `secrets.yml` | writes the service's `Secrets/<service>.env` (mode 0600) |
| `compose_deploy.yml` | templates `compose.yaml` into `Projects/<service>`, `docker compose up`, then checks the containers run and aren't restart-looping |
| `cleanup.yml` | stops and removes the containers, the compose file and the secrets file; `DELETE_DATA=true` also removes `Stacks/<service>`, `DELETE_IMAGES=true` the images |
| `status.yml`, `upgrade.yml` | container status; pull and recreate (skipped when the service is frozen) |

## Layout on the host

```text
<install_root>/            default ~/Docker
├── Projects/<service>/    compose.yaml (Ansible managed)
├── Stacks/<service>/      the service's data
├── Secrets/<service>.env  credentials, mode 0600
└── Backups/<service>/     archives from the roles' backup tasks
```

## Host settings

Set these per host or group in your inventory:

| Variable | Default | Purpose |
| --- | --- | --- |
| `install_root` | `~/Docker` of `ansible_user` | where the layout above lives |
| `install_root_owner`, `install_root_group` | `ansible_user` | owner of the layout (e.g. a NAS apps user) |
| `docker_become` | `false` | `true` when docker commands need sudo on the host |
| `docker_host_macos` | `false` | `true` for macOS with OrbStack or Docker Desktop: no sudo, no chown to container UIDs |
| `docker_ingress` | `traefik` | how services are reached: `traefik` (shared networks + labels), `ports` (published on localhost), `orbstack` |

## The service contract

Each service role describes itself in `service_properties` (its `defaults/main.yml`): name,
project/stack/secrets paths, container names, networks, data directories, images, and the
`DELETE_DATA` / `DELETE_IMAGES` switches. `_base` works only from that, so a new service is
a `defaults/main.yml`, a `compose.yaml.j2` and short task files that include `_base`.
