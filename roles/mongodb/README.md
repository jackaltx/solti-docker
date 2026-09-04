# mongodb role

Deploys MongoDB with an optional mongo-express web UI via Docker Compose with Traefik integration.
The MongoDB port is not exposed to the host by default — services connect via the Docker network.

## Lifecycle

```bash
# First time — create directories (one-time per host)
./svc-manage.sh -i inventory/dockarr.yml mongodb prepare

# Deploy
export MONGODB_ROOT_USER=jackaltx
export MONGODB_ROOT_PASSWORD=yourpassword
./svc-manage.sh -i inventory/dockarr.yml mongodb deploy

# Verify — container running + mongosh ping
./svc-manage.sh -i inventory/dockarr.yml mongodb verify

# Remove (preserves Stacks/ data)
./svc-manage.sh -i inventory/dockarr.yml mongodb remove

# Remove including all databases
DELETE_DATA=true ./svc-manage.sh -i inventory/dockarr.yml mongodb remove
```

## Access

| Endpoint | URL | Notes |
|----------|-----|-------|
| MongoDB | Docker network only (default) | `mongodb:27017` from other containers |
| mongo-express | `https://mongo-express.{{ domain }}` | Web UI via Traefik |
| Host direct | `{{ mongodb_host_port }}` | Only if `mongodb_host_port` is set |

Connect from another container on the same Docker network:

```bash
mongosh mongodb://jackaltx:password@mongodb:27017/admin
```

Connect from the host (requires `mongodb_host_port` set):

```bash
mongosh mongodb://jackaltx:password@127.0.0.1:27017/admin
```

## Credentials

Currently read from shell environment variables at deploy time.
Vault wiring is planned — see `group_vars/mongodb_svc.yml`.

```bash
export MONGODB_ROOT_USER=jackaltx
export MONGODB_ROOT_PASSWORD=yourpassword
```

## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `mongodb_version` | `latest` | MongoDB image tag |
| `mongodb_freeze` | `false` | Skip image pull on deploy |
| `mongodb_root_user` | env `MONGODB_ROOT_USER` | Admin username |
| `mongodb_root_password` | env `MONGODB_ROOT_PASSWORD` | Admin password (required) |
| `mongodb_enable_gui` | `true` | Deploy mongo-express UI |
| `mongodb_express_host` | `mongo-express` | Traefik subdomain for mongo-express |
| `mongodb_host_port` | `""` | Host port binding — empty disables host exposure |

To expose MongoDB on the host for external connections:

```yaml
# inventory/dockarr.yml — under the host entry
mongodb_host_port: "127.0.0.1:27017"
```

## Known Gotchas

**No host exposure by default**: `mongodb_host_port` defaults to `""` — MongoDB is only reachable
from other containers on the `backend_storage` Docker network. This is intentional. Set
`mongodb_host_port` explicitly if bots or other external services need a direct TCP connection.

**Data directory ownership**: MongoDB runs as uid 999. If the `Stacks/mongodb/data/` directory
is root-owned (e.g. after a manual docker run), MongoDB will fail to start. Fix:
`sudo chown -R 999:999 ~/Docker/Stacks/mongodb/`

**Vault wiring pending**: Unlike redis and rustfs, mongodb credentials are not yet pulled from
Vault — they are still read from shell env vars. Wiring follows the same pattern as redis:
add a `kv/hosts/<host>/mongodb` entry in LabSecrets.yml, import to Vault, then update
`group_vars/mongodb_svc.yml` to use the `community.hashi_vault` lookup.
