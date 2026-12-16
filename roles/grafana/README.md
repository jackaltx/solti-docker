# grafana role

Deploys Grafana via Docker Compose with Traefik integration.

## Volume ownership

The official `grafana/grafana` image runs as **uid 472 / gid 472** and does not
chown bind-mount directories at startup. The host directories under
`Stacks/grafana/` must be pre-owned by 472 or the container will crash-loop
immediately with a permission error.

This role's `prerequisites.yml` handles it by running `chown -R 472:472` on the
stack directory after `_base/prepare` creates it. It also removes world access from every file
under the stack directory except `plugins/` (`grafana.db` holds users, sessions and datasource
secrets; plugins are public code grafana reinstalls world-readable at every start); `verify`
fails if any other file is world-readable. Directories keep their modes, since `_base/prepare` runs as
the deploy user and must traverse them. `backup` reads the files with sudo for the same reason.

If you ever see grafana restarting with `ExitCode: 1` right after deploy, check
ownership first: `ssh <host> ls -lan ~/Docker/Stacks/grafana/`

## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `grafana_host` | `grafana` | Traefik subdomain (FQDN = `grafana_host.domain`) |
| `grafana_port` | `3000` | Internal container port |
| `grafana_version` | `latest` | Image tag |
| `grafana_admin_user` | env `GRAFANA_ADMIN_USER` | Admin username |
| `grafana_admin_password` | env `GRAFANA_ADMIN_PASSWORD` | Admin password (required) |
| `grafana_extra_entrypoints` | `[]` | Extra routers, `{name, allow}`: one per Traefik entrypoint from `traefik_extra_entrypoints`, all paths, plain HTTP, limited to the `allow` CIDRs (required, never empty; other sources get 403) |

## Extra entrypoints

For reaching Grafana over one more path, such as a WireGuard tunnel from a reverse proxy on
another host, without opening the main router:

```yaml
traefik_extra_entrypoints: [{name: tunnel, port: 8081}]          # traefik_svc
grafana_extra_entrypoints: [{name: tunnel, allow: [10.10.0.1/32]}]  # grafana_svc
```

- Deploy traefik first (it publishes the port), then grafana (it adds the router).
- Traefik's allow-list sees the real client address: Docker's NAT keeps it for traffic from
  other hosts. A client on the Docker host itself appears as the Docker gateway instead.
- Grafana's `root_url` is unchanged, so its links still name `grafana_host.domain`.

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
./svc-manage.sh -i inventory/hosts/<host>.yml grafana deploy
```
