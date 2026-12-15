# cyberchef

Deploys [CyberChef](https://github.com/gchq/CyberChef), the browser tool for encoding, decoding and data analysis, with Docker Compose.

Image: `mpepping/cyberchef:<version>`. Stateless: no data directory, nothing to back up. Verify also waits for the container's healthcheck.

## Use

From a clone of the collection repo:

```bash
./svc-manage.sh -i inventory/hosts/<host>.yml cyberchef prepare   # directories
./svc-manage.sh -i inventory/hosts/<host>.yml cyberchef deploy    # template compose.yaml, compose up
./svc-manage.sh -i inventory/hosts/<host>.yml cyberchef verify    # container exists and is running
./svc-manage.sh -i inventory/hosts/<host>.yml cyberchef remove    # DELETE_DATA=true also drops data
```

From a playbook, with the collection installed from Galaxy:

```yaml
- hosts: docker_hosts
  roles:
    - role: jackaltx.solti_docker.cyberchef
  # verify, status, upgrade: include_role with tasks_from: verify.yml (etc.)
```

## Variables

| Variable | Default | Purpose |
| --- | --- | --- |
| `cyberchef_state` | `present` | `absent` removes the service |
| `cyberchef_version` | `latest` | image tag |
| `cyberchef_freeze` | `false` | `true` makes `upgrade` a no-op (no pull, no recreate) |
| `cyberchef_host` | `cyberchef` | host name; Traefik routes `<cyberchef_host>.<domain>` |
| `cyberchef_port` | `8000` | published port when `docker_ingress: ports` |

Shared settings (`install_root`, `docker_ingress`, `docker_become`) are described in the
[`_base` README](../_base/README.md).

## Networking

Follows `docker_ingress`: `traefik` joins the `backend_storage` network with Traefik labels; `ports` publishes `127.0.0.1:8000`; `orbstack` uses no network.
