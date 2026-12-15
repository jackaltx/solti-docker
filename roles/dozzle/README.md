# dozzle

Deploys [Dozzle](https://dozzle.dev/), a web viewer for container logs, with Docker Compose.

Image: `amir20/dozzle:<version>`. Stateless. It mounts the Docker socket read-only to read logs, so anyone who can reach it can read every container's logs: keep it behind Traefik or on localhost.

## Use

From a clone of the collection repo:

```bash
./svc-manage.sh -i inventory/hosts/<host>.yml dozzle prepare   # directories
./svc-manage.sh -i inventory/hosts/<host>.yml dozzle deploy    # template compose.yaml, compose up
./svc-manage.sh -i inventory/hosts/<host>.yml dozzle verify    # container exists and is running
./svc-manage.sh -i inventory/hosts/<host>.yml dozzle remove    # DELETE_DATA=true also drops data
```

From a playbook, with the collection installed from Galaxy:

```yaml
- hosts: docker_hosts
  roles:
    - role: jackaltx.solti_docker.dozzle
  # verify, status, upgrade: include_role with tasks_from: verify.yml (etc.)
```

## Variables

| Variable | Default | Purpose |
| --- | --- | --- |
| `dozzle_state` | `present` | `absent` removes the service |
| `dozzle_version` | `latest` | image tag |
| `dozzle_freeze` | `false` | `true` makes `upgrade` a no-op (no pull, no recreate) |
| `dozzle_host` | `dozzle` | host name; Traefik routes `<dozzle_host>.<domain>` |
| `dozzle_level` | `info` | Dozzle log level |
| `dozzle_tailsize` | `300` | lines shown when a log opens |
| `dozzle_filter` | `status=running` | which containers are listed |

Shared settings (`install_root`, `docker_ingress`, `docker_become`) are described in the
[`_base` README](../_base/README.md).

## Networking

Joins the external `backend_media` network (created by the `traefik` role, or by you) with Traefik labels; no `ports` mode.
