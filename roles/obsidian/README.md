# obsidian

Obsidian desktop app in the browser (KasmVNC/Selkies), image `lscr.io/linuxserver/obsidian`.
Served through Traefik at `https://<obsidian_host>.<domain>`, limited to `obsidian_allowlist_range`.

## Lifecycle

```bash
source ~/.secrets/LabProvision
./svc-manage.sh -i inventory/hosts -h dockarr obsidian prepare       # create Stacks dirs
./svc-manage.sh -i inventory/hosts -h dockarr obsidian deploy        # dirs + seed vaults + compose up
./svc-manage.sh -i inventory/hosts -h dockarr obsidian verify        # container running
./svc-manage.sh -i inventory/hosts -h dockarr obsidian seed_vaults   # register vaults only
./svc-manage.sh -i inventory/hosts -h dockarr obsidian upgrade       # pull latest + recreate
./svc-manage.sh -i inventory/hosts -h dockarr obsidian remove
DELETE_DATA=true DELETE_IMAGES=true ./svc-manage.sh -i inventory/hosts -h dockarr obsidian remove   # total remove
```

## Key Variables

| Name | Default | Source | Purpose |
| --- | --- | --- | --- |
| `obsidian_version` | `latest` | defaults / inventory | Image tag |
| `obsidian_host` | `obsidian1` | inventory | Hostname under `domain` for the Traefik router |
| `obsidian_allowlist_range` | `192.168.0.0/16` | inventory | Traefik IP allowlist |
| `obsidian_vaults` | `[]` | inventory | Vault folder names to create and register (see below) |
| `obsidian_vaults_mount` | `/vaults` | defaults | Container path of `Stacks/obsidian/vaults` |

## Vault seeding

The in-app "select a folder" picker does nothing in this image (no xdg-desktop-portal), so
vaults are registered from Ansible instead. For each name in `obsidian_vaults`,
`tasks/seed_vaults.yml`:

- creates `Stacks/obsidian/vaults/<name>` owned by `service_puid`
- adds `/vaults/<name>` to `config/.config/obsidian/obsidian.json` if it isn't there, keeping
  everything the app already wrote (other vaults, settings)
- marks the first new vault `open` only if no vault is open yet
- uses a stable id (`sha1(name)[:16]`), so reruns change nothing

```yaml
# solti-inventory/solti-docker/<host>.yml
obsidian_vaults: ["solti"]
```

Prefer one vault with folders inside it: each folder directly under `vaults/` is a separate
vault, a folder created there is invisible until registered, and switching vaults opens a new
window (closing the last window exits the app — `docker restart obsidian`).

Removing a name from the list does not unregister or delete the vault.

## Credentials

None. Access is limited by the Traefik allowlist only.

## Gotchas

- `obsidian.json` is written only while the container is stopped: Obsidian rewrites it from
  memory on exit, which would drop the new entries. `seed_vaults` stops and starts the container
  only when it has something to add.
- After one vault is open, "Open folder as vault" also uses the broken picker — add vaults via
  `obsidian_vaults` instead.
- Files written into a vault from outside (e.g. molecule over NFS) may not show up until the
  vault is reloaded; Obsidian's file watcher doesn't see remote NFS writes.
- `config/core` crash dumps can grow large (~900 MB seen); safe to delete.
