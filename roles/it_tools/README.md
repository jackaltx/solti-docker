# it_tools

Deploys [IT-Tools](https://github.com/CorentinTh/it-tools), a collection of small developer utilities, with Docker Compose.

Image: `corentinth/it-tools:<version>`. Stateless: no data directory, nothing to back up.

## Use

From a clone of the collection repo:

```bash
./svc-manage.sh -i inventory/hosts/<host>.yml it-tools prepare   # directories
./svc-manage.sh -i inventory/hosts/<host>.yml it-tools deploy    # template compose.yaml, compose up
./svc-manage.sh -i inventory/hosts/<host>.yml it-tools verify    # container exists and is running
./svc-manage.sh -i inventory/hosts/<host>.yml it-tools remove    # DELETE_DATA=true also drops data
```

From a playbook, with the collection installed from Galaxy:

```yaml
- hosts: docker_hosts
  roles:
    - role: jackaltx.solti_docker.it_tools
  # verify, status, upgrade: include_role with tasks_from: verify.yml (etc.)
```

## Variables

| Variable | Default | Purpose |
| --- | --- | --- |
| `it_tools_state` | `present` | `absent` removes the service |
| `it_tools_version` | `latest` | image tag |
| `it_tools_freeze` | `false` | `true` makes `upgrade` a no-op (no pull, no recreate) |
| `it_tools_host` | `it-tools` | host name; Traefik routes `<it_tools_host>.<domain>` |
| `it_tools_port` | `80` | published port when `docker_ingress: ports` |

Shared settings (`install_root`, `docker_ingress`, `docker_become`) are described in the
[`_base` README](../_base/README.md).

## Networking

Follows `docker_ingress`: `traefik` joins the `backend_storage` network with Traefik labels; `ports` publishes `127.0.0.1:80`; `orbstack` uses no network.

The role is `it_tools` (Galaxy rejects hyphens in role names); the service, container and directories are `it-tools`, and `svc-manage.sh it-tools ...` finds the role. Variables and inventory groups use `it_tools`.
