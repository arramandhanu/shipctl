# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.8.1] - 2026-12-29

### Changed
- Installer now adds its bin directory to PATH automatically (zsh, bash, fish); set `SHIPCTL_NO_MODIFY_PATH=1` to opt out
- Installer links `shipctl` into a directory already on PATH (user dir, or `/usr/local/bin` via sudo) so it works immediately in the current shell
- Installer now installs the real zsh completion file (`_shipctl`) instead of the bash one

### Fixed
- Helm: build commands as arrays instead of `eval` strings (command-injection risk)
- `catalog_list` fallback (no `jq`) now matches compact JSON
- `check_env_vars` tests now pass variable names to the function

### Changed
- Removed tracked `release.tar.gz` and the outdated v0.0.2 audit file
- README version badge aligned with 0.8.1
- `softprops/action-gh-release` bumped to v2; added ShellCheck CI job

## [0.0.2] - 2026-06-07

### Added
- **Service Catalog** (`shipctl catalog`) - Service registry with list, register, search, sync
- **Developer Portal** (`shipctl portal`) - Local web UI for deployment dashboard
- **GitOps Mode** (`shipctl gitops`) - Declarative deployments with drift detection
  - `init`, `generate`, `capture`, `diff`, `drift`, `sync`, `watch`
- **RBAC** (`shipctl rbac`) - Role-based access control with audit logging
  - `users`, `add-user`, `remove-user`, `update-user`, `audit`, `check`, `whoami`
- **Drift Detection** - Automatic detection of desired vs actual state
- **Doctor Command** (`shipctl doctor`) - Comprehensive environment diagnostics
- **Status Command** (`shipctl status`) - Service deployment status
- **Logs Command** (`shipctl logs`) - Container log viewer
- **Deployment Locking** - Prevents concurrent deployments to same service
- **History & Notifications** - Now wired in deploy flow (was dead code)
- Behavioral unit tests for catalog, gitops, rbac modules
- Test fixtures and mock helpers

### Security
- Fixed SEC-01: Password now uses temp file (avoids `/proc` exposure)
- Fixed SEC-02: Replaced `eval` with function reference in retry
- Fixed SEC-03: SSH now uses `StrictHostKeyChecking=yes`

### Compatibility
- Fixed bash 3.x compatibility (macOS default bash)
- Fixed macOS `sed -i` compatibility

### Changed
- Version updated to 0.0.2
- Orchestrator dry-run support added
- Provider rollback support added

## [0.0.1] - 2026-03-02

### Added
- Multi-service deployment with single `shipctl` command
- Pre-flight checks (Docker, SSH, Git, Dockerfile, disk space)
- Dry-run mode for previewing deployments
- Rollback capability to previous versions
- Multi-environment support (staging, production, custom)
- HTTP and TCP health checks after deployment
- Git repository URL support (SSH/HTTPS, branch/tag/commit, monorepo subdirectory)
- Flexible configuration system
  - Per-project config (`./deploy.env`)
  - Global user config (`~/.config/shipctl/`)
  - System-wide config (`/etc/shipctl/`)
  - Custom config path (`--config` flag)
  - `shipctl init` command for setup
- Shell autocompletion for Bash and Zsh
- Local deployment mode (no SSH required)
- Multi-orchestration support
  - Docker Compose (default)
  - Docker Swarm
  - Kubernetes
- Cloud provider support
  - AWS (ECR + ECS)
  - GCP (Artifact Registry + Cloud Run)
  - Azure (ACR + ACI)
  - Alibaba Cloud (ACR + ECI)
- Homebrew package support
- Quick install script (`install.sh`)
- CI installer for pipelines (`scripts/ci-install.sh`)
- CI/CD integration templates
  - GitHub Actions (deploy + CI test workflows)
  - GitLab CI (with release automation)
  - Bitbucket Pipelines (with release automation)
- Test suite with syntax and function existence checks
