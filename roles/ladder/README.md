# ladder

Deploys [13ft](https://github.com/wasi-master/13ft), a small proxy that fetches a page as a search-engine crawler would, with Docker Compose.

Image: `ghcr.io/wasi-master/13ft:<version>`. Stateless: nothing to back up.

## Use

From a clone of the collection repo:

```bash
./svc-manage.sh -i inventory/hosts/<host>.yml ladder prepare   # directories
./svc-manage.sh -i inventory/hosts/<host>.yml ladder deploy    # template compose.yaml, compose up
./svc-manage.sh -i inventory/hosts/<host>.yml ladder verify    # container exists and is running
./svc-manage.sh -i inventory/hosts/<host>.yml ladder remove    # DELETE_DATA=true also drops data
```

From a playbook, with the collection installed from Galaxy:

```yaml
- hosts: docker_hosts
  roles:
    - role: jackaltx.solti_docker.ladder
  # verify, status, upgrade: include_role with tasks_from: verify.yml (etc.)
```

## Variables

| Variable | Default | Purpose |
| --- | --- | --- |
| `ladder_state` | `present` | `absent` removes the service |
| `ladder_version` | `latest` | image tag |
| `ladder_freeze` | `false` | `true` makes `upgrade` a no-op (no pull, no recreate) |
| `ladder_host` | `ladder` | host name; Traefik routes `<ladder_host>.<domain>` |

Shared settings (`install_root`, `docker_ingress`, `docker_become`) are described in the
[`_base` README](../_base/README.md).

## Networking

Joins the external `backend_media` network (created by the `traefik` role, or by you) with Traefik labels; no `ports` mode.
