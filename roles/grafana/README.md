# grafana role

Deploys Grafana via Docker Compose with Traefik integration.

## Volume ownership

The official `grafana/grafana` image runs as **uid 472 / gid 472** and does not
chown bind-mount directories at startup. The host directories under
`Stacks/grafana/` must be pre-owned by 472 or the container will crash-loop
immediately with a permission error.

This role's `prepare.yml` handles it by running `chown -R 472:472` on the
stack directory after `_base/prepare` creates it.

If you ever see grafana restarting with `ExitCode: 1` right after deploy, check
ownership first: `ssh dockarr ls -lan ~/Docker/Stacks/grafana/`

## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `grafana_host` | `grafana` | Traefik subdomain (FQDN = `grafana_host.domain`) |
| `grafana_port` | `3000` | Internal container port |
| `grafana_version` | `latest` | Image tag |
| `grafana_admin_user` | env `GRAFANA_ADMIN_USER` | Admin username |
| `grafana_admin_password` | env `GRAFANA_ADMIN_PASSWORD` | Admin password (required) |

## InfluxDB3 Datasource Auth

When configuring an InfluxDB3 datasource, Grafana does **not** add the auth scheme automatically. In the Custom HTTP Headers section:

- Header: `Authorization`
- Value: `Token <your-token>` — the word `Token`, a space, then the raw token

Entering just the raw token produces: `InfluxDB returned error: Authorization header was malformed`

The token lives in `/etc/default/telegraf` on the monitoring host as the `LOCALHOST` env var.

## Deploy

```bash
export GRAFANA_ADMIN_USER=admin
export GRAFANA_ADMIN_PASSWORD=yourpassword
./svc-manage.sh -i inventory/hosts/dockarr.yml grafana deploy
```
