# rustfs role

Deploys RustFS (S3-compatible object storage) via Docker Compose with Traefik integration.

## Volume ownership

The `rustfs/rustfs` image runs as **uid 10001** and does not chown bind-mount
directories at startup. The host `Stacks/rustfs/` directory must be pre-owned
by 10001 before the container starts.

This role's `prerequisites.yml` handles it with `become: true` to chown the
stack dir to 10001 before compose up.

See also: the `SQLITE_READONLY` / write-failure symptom documented in CLAUDE.md
under "stale root-owned data" — if rustfs was ever started without proper uid
setup, files may be root-owned and need manual chown before redeploying.

## Health check note

RustFS requires auth on all endpoints including health checks — a **403 response
is healthy**. The verify task accepts `http_code in [200, 403]`.

## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `rustfs_api_host` | `rustfs` | Traefik subdomain for S3 API |
| `rustfs_console_host` | `rustfs-console` | Traefik subdomain for web console |
| `rustfs_version` | `latest` | Image tag |
| `rustfs_access_key` | env `RUSTFS_ACCESS_KEY` | S3 access key (required) |
| `rustfs_secret_key` | env `RUSTFS_SECRET_KEY` | S3 secret key (required) |
