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
| `grafana_extra_entrypoints` | `[]` | Extra routers, `{name, allow, paths}`: one per Traefik entrypoint from `traefik_extra_entrypoints`, plain HTTP, limited to the `allow` CIDRs (required, never empty; other sources get 403). Optional `paths`: the path prefixes the router accepts (others get Traefik's 404); none = all paths |
| `grafana_external_snapshots` | `false` | External snapshots (`GF_SNAPSHOTS_EXTERNAL_ENABLED`): publish a dashboard's data to an outside service (snapshots.raintank.io). Grafana's own default is on |
| `grafana_allow_embedding` | `false` | Let pages frame Grafana (`GF_SECURITY_ALLOW_EMBEDDING`). Every Grafana router then also sends `Content-Security-Policy: frame-ancestors 'self'`, so only a page on the same host may frame it |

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
- `paths` narrows a door to what it's for. For externally shared dashboards only:
  `paths: [/public-dashboards/, /api/public/dashboards/, /public/]` (the share page, its API, and
  the static files). Login, the data source API and the full UI then never reach Grafana.

## Framing

Grafana refuses to be framed (`X-Frame-Options: deny`). `grafana_allow_embedding: true` lifts that
for a landing page that frames shared dashboards. Grafana alone would then accept *any* framing
site, logged-in UI included, so the role adds a Traefik headers middleware (`grafana-frame`,
`frame-ancestors 'self'`) to every Grafana router: only a page served from the same host (scheme
and port too) may frame it. A reverse proxy in front must pass that header through.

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
