# traefik

Deploys [Traefik](https://traefik.io/) as the reverse proxy for the other services, with
Let's Encrypt certificates through the **Linode DNS** challenge. Deploy it first: it creates
the shared Docker networks the other roles join.

## Use

```bash
export LINODE_TOKEN=<Linode API token with Domains read/write>
./svc-manage.sh -i inventory/hosts/<host>.yml traefik prepare
./svc-manage.sh -i inventory/hosts/<host>.yml traefik deploy
./svc-manage.sh -i inventory/hosts/<host>.yml traefik verify   # container, networks, ping endpoint
```

## Variables

| Variable | Default | Purpose |
| --- | --- | --- |
| `traefik_version` | `latest` | image tag |
| `traefik_host` | `docker` | dashboard host name (`<traefik_host>.<domain>`) |
| `traefik_bind_ip` | `127.0.0.1` | address the HTTP/HTTPS ports bind to; set the host's LAN IP to serve the network |
| `traefik_http_port`, `traefik_https_port` | `80`, `443` | published ports |
| `traefik_acme_email` | `admin@example.com` | Let's Encrypt account email |
| `traefik_dashboard_allowlist` | `192.168.0.0/16` | source range allowed to reach the dashboard |
| `traefik_linode_token` | env `LINODE_TOKEN` | DNS challenge token |
| `traefik_dashboard_auth` | **none: required** | dashboard basic-auth user, `user:<bcrypt hash>` from `htpasswd -nbB user password` (single `$`; the template escapes it for compose) |
| `traefik_networks` | `backend_storage`, `backend_media`, `traefik_public` | Docker networks created for the services |
| `traefik_access_log_status_codes` | `[]` | access log status filter (e.g. `["200", "400-499"]`); empty logs every response. Until 2026-12 the role hardcoded `200`, `400-404`, `500-503`, which hid redirects, 304s, 429s and 504s |
| `traefik_access_log_headers` | `{User-Agent: redact}` | headers written to the access log (`keep`/`redact`/`drop`); all others are dropped. `Cookie`, `Set-Cookie`, `Authorization` may only be `drop` |
| `traefik_log_rotate` | `false` | logrotate on the host for the access log (daily, `traefik_log_rotate_keep` = 14, compressed; `USR1` makes Traefik reopen it); the log directory becomes 0750, group `traefik_log_group` (`adm`) |
| `traefik_extra_entrypoints` | `[]` | extra plain-HTTP entrypoints, `{name, port, bind_ip}`; each is published on `bind_ip` (default `traefik_bind_ip`) and `port`. A service role adds the router and its allow-list (see grafana's `grafana_extra_entrypoints`) |

`domain` and `traefik_dashboard_auth` have no defaults in the role; set them in your inventory
(example: `inventory/group_vars/traefik_svc.yml.example` in the repo).
`domain` is the zone services are published under: `<svc>_host.<domain>`.

## Notes

- Only the Linode DNS provider is wired up. Another provider means changing the compose
  template's environment and `certificatesresolvers` settings.
- Linode API tokens expire; when the token stops working, renewals fail silently until a
  certificate expires. Put the token's expiry date where you will see it.
- **Access log:** JSON at `Stacks/traefik/log/access.log`. Headers are dropped unless listed
  in `traefik_access_log_headers`; until 2026-12 the role kept them all, cookies included, so an
  older log may hold session cookies. `verify` sends a request with a `Cookie` header and fails
  if the log records it. Rotate on demand: `./svc-manage.sh … traefik rotate_log`.
- **Extra entrypoints** serve one path only some clients should use, for example a WireGuard
  tunnel from a reverse proxy elsewhere. Publish them on an address that exists at boot (the LAN
  address, not the tunnel's): a Docker port on an address that isn't there yet stops the whole
  Traefik container from starting, and every service behind it. Limit who reaches the port with
  the router's allow-list and, on the host, a firewall.
- Hosts without Traefik use `docker_ingress: ports` (see [`_base`](../_base/README.md)); the
  services that only support Traefik then need the networks created by hand.
