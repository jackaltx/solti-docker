# /new-svc — Add a new Docker Compose service

Add a new Docker Compose service to the solti-docker collection. Creates the full role skeleton and updates all required files in one pass.

## Usage

`/new-svc <service-name>`

If `<service-name>` is not provided, ask for it first.

## Step 1: Collect parameters

Use AskUserQuestion to gather any parameters not already known. Ask all at once:

- **Image**: Full image reference (e.g., `lscr.io/linuxserver/someapp:latest`)
- **Port**: Web UI port exposed inside the container (used for Traefik loadbalancer)
- **Network**: Which Docker network to join. Convention:
  - `backend_storage` — default for tools, management UIs, databases, infrastructure
  - `backend_media` — media servers and their clients (jellyfin, arr-stack, dozzle, etc.)
- **Image type**: LinuxServer.io images (lscr.io/linuxserver/*) need PUID/PGID/TZ env vars and a `/config` volume. All other images use plain bind mounts — check the upstream compose example for the correct volume path inside the container.
- **Secrets**: Does this service need credentials? If yes, ask for the env var names (e.g., `MYAPP_PASSWORD`).
- **Docker socket access**: Does the service need to read `/var/run/docker.sock`? If yes, add `group_add: ["{{ docker_gid }}"]` alongside `user:` in the compose template. `docker_gid` is a host var (dockarr: `"994"`).

## Step 2: Derive names

Given `SERVICE` (the service name, e.g., `myapp`):

- `SERVICE_VAR` = SERVICE with hyphens replaced by underscores (e.g., `my_app`)
- All Ansible variable names use `SERVICE_VAR` as prefix
- All file/directory names use `SERVICE` as-is

## Step 3: Create role files

Create these 7 files. Substitute SERVICE, SERVICE_VAR, IMAGE, PORT, NETWORK throughout.

### `roles/SERVICE/defaults/main.yml`

```yaml
---
SERVICE_VAR_state: present

SERVICE_VAR_image: "IMAGE"
SERVICE_VAR_host: "SERVICE"
SERVICE_VAR_port: "PORT"

service_properties:
  name: "SERVICE"
  project_dir: "{{ install_root }}/Projects/SERVICE"
  stack_dir: "{{ install_root }}/Stacks/SERVICE"
  secrets_file: "{{ install_root }}/Secrets/SERVICE.env"
  container_names:
    - "SERVICE"
  compose_networks:
    - "NETWORK"
  dirs: []
  delete_data: "{{ lookup('env', 'DELETE_DATA') | default(false) | bool }}"
  delete_images: "{{ lookup('env', 'DELETE_IMAGES') | default(false) | bool }}"
  images:
    - "{{ SERVICE_VAR_image }}"
```

If secrets are needed, add credential vars above `service_properties`:

```yaml
SERVICE_VAR_password: "{{ lookup('env', 'MYAPP_PASSWORD') | default('') }}"
```

### `roles/SERVICE/tasks/main.yml`

```yaml
---
- name: Validate state parameter
  ansible.builtin.fail:
    msg: "SERVICE_VAR_state must be one of: prepare, present, absent"
  when: SERVICE_VAR_state not in ['prepare', 'present', 'absent']

- name: Prepare SERVICE
  when: SERVICE_VAR_state == 'prepare'
  block:
    - ansible.builtin.include_tasks:
        file: "../_base/tasks/prepare.yml"

- name: Deploy SERVICE
  when: SERVICE_VAR_state == 'present'
  block:
    - ansible.builtin.include_tasks:
        file: prepare.yml
    - ansible.builtin.include_tasks:
        file: "../_base/tasks/secrets.yml"
    - ansible.builtin.include_tasks:
        file: "../_base/tasks/compose_deploy.yml"

- name: Remove SERVICE
  when: SERVICE_VAR_state == 'absent'
  block:
    - ansible.builtin.include_tasks:
        file: "../_base/tasks/cleanup.yml"
      vars:
        service_state: absent
```

### `roles/SERVICE/tasks/prepare.yml`

```yaml
---
- ansible.builtin.include_tasks:
    file: "../_base/tasks/prepare.yml"
```

### `roles/SERVICE/tasks/verify.yml`

```yaml
---
- name: Check SERVICE container info
  become: "{{ docker_become }}"
  community.docker.docker_container_info:
    name: SERVICE
  register: SERVICE_VAR_info

- name: Assert SERVICE is running
  ansible.builtin.assert:
    that: SERVICE_VAR_info.container.State.Status == 'running'
    fail_msg: "SERVICE container is not running (status: {{ SERVICE_VAR_info.container.State.Status }})"

- name: Report SERVICE status
  ansible.builtin.debug:
    msg: "SERVICE is running — uptime: {{ SERVICE_VAR_info.container.State.StartedAt }}"
```

### `roles/SERVICE/tasks/upgrade.yml`

```yaml
---
- ansible.builtin.include_tasks:
    file: "../_base/tasks/upgrade.yml"
```

### `roles/SERVICE/templates/compose.yaml.j2`

**LinuxServer.io pattern** (lscr.io/linuxserver/* images):

```yaml
# Ansible managed — do not edit directly
networks:
  NETWORK:
    external: true

services:
  SERVICE:
    image: {{ SERVICE_VAR_image }}
    container_name: SERVICE
    restart: unless-stopped
    networks:
      - NETWORK
    environment:
      - PUID={{ service_puid }}
      - PGID={{ service_pgid }}
      - TZ={{ service_tz }}
    volumes:
      - /etc/localtime:/etc/localtime:ro
      - {{ service_properties.stack_dir }}/config:/config
    labels:
      - "traefik.enable=true"
      - "traefik.docker.network=NETWORK"
      - "traefik.http.routers.SERVICE.rule=Host(`{{ SERVICE_VAR_host }}.{{ domain }}`)"
      - "traefik.http.routers.SERVICE.entrypoints=websecure"
      - "traefik.http.routers.SERVICE.tls.certresolver=letsencrypt"
      - "traefik.http.services.SERVICE.loadbalancer.server.port={{ SERVICE_VAR_port }}"
```

**Plain pattern** (all other images):

```yaml
# Ansible managed — do not edit directly
networks:
  NETWORK:
    external: true

services:
  SERVICE:
    image: {{ SERVICE_VAR_image }}
    container_name: SERVICE
    restart: unless-stopped
    networks:
      - NETWORK
    volumes:
      - /etc/localtime:/etc/localtime:ro
      - {{ service_properties.stack_dir }}:/data
    labels:
      - "traefik.enable=true"
      - "traefik.docker.network=NETWORK"
      - "traefik.http.routers.SERVICE.rule=Host(`{{ SERVICE_VAR_host }}.{{ domain }}`)"
      - "traefik.http.routers.SERVICE.entrypoints=websecure"
      - "traefik.http.routers.SERVICE.tls.certresolver=letsencrypt"
      - "traefik.http.services.SERVICE.loadbalancer.server.port={{ SERVICE_VAR_port }}"
```

If secrets are needed, add `env_file:` under the service:

```yaml
    env_file:
      - {{ service_properties.secrets_file }}
```

### `roles/SERVICE/templates/secrets.env.j2`

If no secrets:

```bash
# SERVICE — no credentials required
```

If secrets needed:

```bash
# SERVICE credentials
MYAPP_PASSWORD={{ SERVICE_VAR_password }}
```

## Step 4: Create group_vars file

### `inventory/group_vars/SERVICE_VAR_svc.yml`

If no service-specific overrides:

```yaml
---
# SERVICE has no service-specific overrides beyond role defaults
```

If secrets needed, add the credential lookups:

```yaml
---
SERVICE_VAR_password: "{{ lookup('env', 'MYAPP_PASSWORD') | default('') }}"
```

## Step 5: Update inventory/hosts/dockarr.yml

Under the host vars section (near the other `*_host:` lines), add:

```yaml
          SERVICE_VAR_host: "SERVICE1"
```

Under the service groups section at the bottom, add:

```yaml
    SERVICE_VAR_svc:
      hosts:
        dockarr:
```

Note: if SERVICE contains hyphens (e.g., `my-app`), the group name uses underscores (`my_app_svc`) but the host var key also uses underscores (`my_app_host`).

## Step 6: Update svc-manage.sh

Add `"SERVICE"` to the `SUPPORTED_SERVICES` array in alphabetical order. The array starts at line ~42.

## Step 7: Update CLAUDE.md

Add a row to the Supported Services table:

```markdown
| SERVICE | Brief description of what it does |
```

## Step 8: Output next steps

After all files are created, output:

```bash
Role created. Run:
  ./svc-manage.sh SERVICE prepare
  ./svc-manage.sh SERVICE deploy
  ./svc-manage.sh SERVICE verify
```

If secrets were configured, also output the env vars that must be exported before deploy.
