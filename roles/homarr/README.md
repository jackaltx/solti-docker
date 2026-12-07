# homarr role

Deploys Homarr dashboard via Docker Compose with Traefik integration.

## Backup and Migration

> **WARNING**: The `backup.yml` and `restore.yml` task files in this role are
> **deprecated and risky**. They produce a raw tarball of the appdata directory
> which bypasses Homarr's own database migration logic. Restoring across
> versions or to a different host with a mismatched schema will silently corrupt
> your data.

**Use the built-in UI export instead:**

1. Management → Tools → Backup → Export
2. Download the ZIP — it includes the DB, encryption key metadata, and schema version
3. On the target host, use the onboarding import flow to restore

**For migration (TrueNAS → dockarr or similar):**
- Keep both instances on the **same version** before migrating
- Export from source via UI, import to target via onboarding
- Use the same `HOMARR_SECRET_KEY` on both hosts or integration secrets will not decrypt

## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `homarr_host` | `home` | Traefik subdomain (FQDN = `homarr_host.domain`) |
| `homarr_version` | `latest` | Image tag — pin this to keep hosts in sync |
| `homarr_secret_key` | env `HOMARR_SECRET_KEY` | Encryption key for integration secrets (required) |

## Deploy

```bash
export HOMARR_SECRET_KEY=yourkey
./svc-manage.sh -i inventory/hosts/dockarr.yml homarr deploy
```
