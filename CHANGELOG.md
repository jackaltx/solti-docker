# Changelog

All notable changes to this collection are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.0.0] - 2026-12-15

First Galaxy release.

### Added

- 13 roles in the package: `_base`, `traefik`, `hashivault`, `redis`, `mongodb`, `rustfs`,
  `gitea`, `grafana`, `cyberchef`, `it_tools`, `dozzle`, `ladder`, `freshrss`
- One lifecycle for every service (prepare, deploy, verify, remove) through `_base`, driven by
  each role's `service_properties`; backup and restore for hashivault, redis, mongodb, gitea,
  grafana and freshrss
- `docker_ingress`: `traefik` (shared networks and labels), `ports` (published on localhost) or
  `orbstack` (macOS)
- hashivault: initialize, unseal, configure, token rotation and status, `tune_token_ttl`,
  import from a YAML file, file-storage backup / restore / `verify_restore` (manifest of value
  hashes, never values)
- `playbooks/prepare-docker-host.yml`: Docker CE, compose and buildx on Debian and Ubuntu
- Molecule `proxmox-clone` scenario: a fresh Debian 12 or 13 VM per run; verify records every
  service's result (run record and Obsidian notes) and fails at the end

### Fixed

- `mongodb_root_user`, `grafana_admin_user` and `minio_root_user` were empty when their
  environment variable was unset; MongoDB refused to start

[Unreleased]: https://github.com/jackaltx/solti-docker/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/jackaltx/solti-docker/releases/tag/v1.0.0
