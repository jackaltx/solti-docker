# Dockhand

## Identity

| | |
|--|--|
| **Homepage** | [dockhand.pro](https://dockhand.pro) |
| **GitHub** | [Finsys/dockhand](https://github.com/Finsys/dockhand) |
| **Docs** | [finsys-dockhand.mintlify.app](https://finsys-dockhand.mintlify.app) |
| **Image** | `fnsys/dockhand:latest` |
| **First release** | December 2025 |
| **Stars** | ~4k (May 2026) |
| **License** | BSL 1.1 — converts to Apache 2.0 on January 1, 2029 |

**License note**: Free for homelab, internal business use, non-profits, and evaluation.
Commercial SaaS hosting is prohibited. Not fully open source today — factor this into
any production trust decision. The Apache 2.0 conversion in 2029 resolves this.

## Tech Stack

- **Frontend**: SvelteKit 2 / Svelte 5, shadcn-svelte, TailwindCSS
- **Backend**: Bun runtime with SvelteKit API routes
- **Database**: SQLite (default) or PostgreSQL
- **Docker**: direct Docker API calls — no shell exec
- **OS layer**: Wolfi (apko) — hardened, minimal, every package declared
- **Default UID**: 1001 (non-root by design)

## Why It's Here

Added as a candidate to replace or consolidate **Arcane** and **Dozzle** on dockarr.
Dockhand is newer (Dec 2025) and growing fast — positioned explicitly as a Portainer
replacement that avoids Portainer's licensing and complexity problems.

This is consistent with the Solti push-forward declarative pattern: services are added
as standardized roles, evaluated in-place, and replaced when something better emerges.
Dockhand is a step in that evolution, not a destination.

## Capabilities

### Container Management

- Start, stop, restart, remove — real-time status
- Live log streaming with ANSI color rendering and auto-refresh
- Interactive shell terminal (xterm.js)
- File browser — browse, upload, download files from containers
- CPU and memory metrics per container

### Compose Stacks

Visual YAML editor (CodeMirror syntax highlighting) with three stack types:

| Type | Description |
|------|-------------|
| **Internal** | Created in Dockhand, stored in its database, fully managed |
| **Git** | Deployed from a Git repo, auto-synced on push via webhooks |
| **Untracked** | Detected running via Docker API but compose file location unknown — can start/stop, cannot edit |

Stack operations: start, stop, restart, down (remove containers/networks/volumes), deploy/redeploy, pull images, force redeploy.

### Git Integration

- GitHub, GitLab, Gitea, and custom Git servers
- SSH and HTTPS authentication
- Branch selection, configurable compose file path
- Webhook endpoint: `POST /api/git/webhooks/{repositoryId}`
- Auto-sync on push, environment variables stored separately from Git (AES-256-GCM encrypted)

### Multi-Host: Hawser Agent

Dockhand manages remote Docker hosts via the **Hawser** agent:

| Mode | Use case |
|------|----------|
| **Standard** | LAN / homelab with static IPs |
| **Edge** | VPN, NAT, firewalled hosts — outbound-only, no inbound ports required |

Install Hawser on TrueNAS → Dockhand on dockarr becomes the control plane for both
hosts. This directly addresses the multi-host visibility need without Portainer.

### Security (all free tier)

- OIDC/SSO authentication
- MFA (TOTP)
- Vulnerability scanning via **Grype** and **Trivy**
- Local user accounts with RBAC (Enterprise)

### REST API

Confirmed API — full programmatic access:

```text
GET  /api/stacks                       List all stacks
POST /api/stacks                       Create internal stack
GET  /api/stacks/:name                 Stack details
GET  /api/stacks/sources               Stack source types
GET  /api/git/stacks                   List Git stacks
POST /api/git/stacks/deploy            Deploy Git stack
POST /api/git/stacks/:name/redeploy    Redeploy Git stack
POST /api/git/webhooks/:id             Webhook trigger
```

Full API reference: [finsys-dockhand.mintlify.app](https://finsys-dockhand.mintlify.app)

### Other

- Image management and registry browsing
- Network and volume management with visual topology
- Scheduling / cron-based automation
- Built-in compose templates for popular apps (one-click deploy)
- Activity log and notifications

## Deployment in This Collection

- **Host**: dockarr only (May 2026)
- **Network**: `backend_storage`
- **URL**: `https://dockhand1.example.com`
- **Role**: `solti-docker/roles/dockhand/`
- **Data**: `~/Docker/Stacks/dockhand/data/` — SQLite DB, git repos, dockhand-managed stacks
- **Ansible projects (browse only)**: `~/Docker/Projects/` mounted at `/ansible-projects:ro`

### UID Override

The image defaults to UID 1001. We run it as `1000:1000` (svcuser, the dockarr user)
with `group_add: ["994"]` (docker group GID on dockarr) for socket access. This aligns
file ownership in the data directory with the host user.

If re-deploying from scratch, chown the data dir before starting:

```bash
chown -R 1000:1000 ~/Docker/Stacks/dockhand/data/
```

See CLAUDE.md Known Gotchas for the full note on stale root-owned data.

## Ansible Integration Model

Ansible (`solti-docker`) is the **source of truth** for all compose files in `Projects/`.
Dockhand will see those running stacks as **Untracked** — it can start/stop them but
cannot edit them (it doesn't know the compose file path).

The `/ansible-projects:ro` mount lets you browse the actual compose files via Dockhand's
file browser without Dockhand "adopting" them as managed stacks.

| Tool | Role |
|------|------|
| Ansible / svc-manage.sh | Deploy, configure, remove (authoritative) |
| Dockhand | Observe, lifecycle control of Untracked; fully manage Internal/Git stacks |

Do not use Dockhand's stack editor to modify Ansible-managed compose files. That path
re-introduces the per-host drift that solti-docker was built to eliminate.

## Landscape Context

| | Arcane | Dockhand | Portainer |
|--|--|--|--|
| License | BSD-3 (fully OSS) | BSL 1.1 → Apache 2029 | Mixed, paywalled |
| First release | 2022 | Dec 2025 | 2017 |
| GitHub stars | ~4.4k | ~4k | ~32k |
| Backend | Go | Bun / SvelteKit | Go |
| Vuln scanning | No | Yes (free) | No (paid) |
| OIDC / SSO | Yes | Yes (free) | Paid tier |
| Multi-host agent | arcane-headless | Hawser | Portainer agent |
| CLI tool | Yes | No | Yes |
| Maturity | High | Early | High |

**vs Arcane**: Arcane is more mature and fully open source. Dockhand is newer with more
security features free. The XDA Developers review (May 2026) concluded Dockhand wins on
selective updates and built-in vulnerability scanning; Arcane wins on community size and
open source purity. Both are valid — this is an evaluation, not a verdict.

**vs Portainer**: Portainer's licensing changes pushed the homelab community toward
alternatives. Dockhand is the most direct replacement attempt. For this use case
(homelab, no commercial SaaS), BSL 1.1 is acceptable and the feature parity is real.

## Agentic C2 Potential

Dockhand's REST API + Hawser multi-host gives an AI agent cheap command-and-control
across a cluster without SSH or Ansible overhead:

- **Query**: container state, health, logs, resource usage across all hosts
- **Act**: restart containers, deploy stacks, pull images, trigger webhooks
- **Scope**: entire cluster from one API endpoint once Hawser agents are deployed

This is too early to invest in (May 2026) but worth naming: Dockhand is a plausible
low-cost agentic C2 layer for a homelab cluster. The Ansible layer handles configuration
truth; Dockhand handles operational reality. An agent that can read both and act on
either covers the full surface.

## Evolution Path

Dockhand fits the **development-ready** deployment tier — installed, functional, useful
for day-to-day visibility, not yet pinned or hardened.

Natural next steps if it proves out:

1. **Pin image tag** — move off `:latest` once a stable release is identified
2. **Hawser on TrueNAS** — add the agent to get single-pane multi-host visibility; consider retiring Dozzle on TrueNAS once log visibility is covered
3. **Retire Arcane** — if Dockhand covers the same management UI use cases; evaluate after 60–90 days of use
4. **API integration** — the confirmed REST API enables querying from monitoring or automation pipelines
5. **OIDC wiring** — connect to lab SSO provider when one exists

## References

- [Dockhand Manual](https://dockhand.pro/manual/)
- [Dockhand Documentation](https://finsys-dockhand.mintlify.app)
- [GitHub: Finsys/dockhand](https://github.com/Finsys/dockhand)
- [XDA: I tried Arcane but Dockhand remains my pick](https://www.xda-developers.com/tried-arcane-for-docker-management-but-dockhand-remains-my-pick/) (May 2026)
- [Bitdoze: Arcane vs Dockhand](https://www.bitdoze.com/arcane-vs-dockhand/)
- [homeserver.page: Dockhand](https://homeserver.page/app/dockhand)
