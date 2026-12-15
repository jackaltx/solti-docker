# freshrss

Deploys [FreshRSS](https://freshrss.org/), a self-hosted feed reader, with Docker Compose (LinuxServer image).

Image: `lscr.io/linuxserver/freshrss:<version>`. Data (feeds, users, database) lives in `<install_root>/Stacks/freshrss`.

## Use

From a clone of the collection repo:

```bash
./svc-manage.sh -i inventory/hosts/<host>.yml freshrss prepare   # directories
./svc-manage.sh -i inventory/hosts/<host>.yml freshrss deploy    # template compose.yaml, compose up
./svc-manage.sh -i inventory/hosts/<host>.yml freshrss verify    # container exists and is running
./svc-manage.sh -i inventory/hosts/<host>.yml freshrss remove    # DELETE_DATA=true also drops data
```

From a playbook, with the collection installed from Galaxy:

```yaml
- hosts: docker_hosts
  roles:
    - role: jackaltx.solti_docker.freshrss
  # verify, status, upgrade: include_role with tasks_from: verify.yml (etc.)
```

## Variables

| Variable | Default | Purpose |
| --- | --- | --- |
| `freshrss_state` | `present` | `absent` removes the service |
| `freshrss_version` | `latest` | image tag |
| `freshrss_freeze` | `false` | `true` makes `upgrade` a no-op (no pull, no recreate) |
| `freshrss_host` | `rss` | host name; Traefik routes `<freshrss_host>.<domain>` |

Shared settings (`install_root`, `docker_ingress`, `docker_become`) are described in the
[`_base` README](../_base/README.md).

## Networking

Joins the external `backend_media` network (created by the `traefik` role, or by you) with Traefik labels; no `ports` mode.

## Backup and restore

```bash
./svc-manage.sh -i inventory/hosts/<host>.yml freshrss backup    # archive of the config dir, fetched to the controller
./svc-manage.sh -i inventory/hosts/<host>.yml freshrss restore   # latest backup; or -e freshrss_restore_file=<path>
```

Restore stops the container, unpacks the archive and fixes ownership to `service_puid`
(the archive may come from a host where the files had another owner).
