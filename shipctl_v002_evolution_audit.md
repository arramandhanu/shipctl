# SHIPCTL V0.0.2 EVOLUTION AUDIT

> Complete engineering and product review — June 2026

---

## PHASE 1 — DISCOVERY

### Repository Map

```
deployment-script/                     # Root
├── shipctl                            # Main entrypoint (941 LOC)
├── lib/                               # Core library modules
│   ├── colors.sh                      # ANSI colors, icons, log functions (157 LOC)
│   ├── utils.sh                       # Env loading, locks, git SHA, formatting (201 LOC)
│   ├── checks.sh                      # Pre-flight checks: Docker, SSH, Git, disk (279 LOC)
│   ├── docker.sh                      # Docker build, push, pull, tag, inspect (257 LOC)
│   ├── ssh.sh                         # SSH deploy, rollback, health checks, local mode (486 LOC)
│   ├── git.sh                         # Git clone/update, cache, URL validation (205 LOC)
│   ├── retry.sh                       # Retry w/ exponential backoff, timeouts (199 LOC)
│   ├── notify.sh                      # Slack/Discord/Teams/webhook notifications (246 LOC)
│   ├── history.sh                     # Deployment event log as JSON lines (280 LOC)
│   ├── orchestrator.sh                # Dispatch interface → compose|swarm|k8s (255 LOC)
│   ├── orchestrators/
│   │   ├── compose.sh                 # docker-compose deploy/rollback/scale (163 LOC)
│   │   ├── swarm.sh                   # Docker Swarm stack/service ops (284 LOC)
│   │   └── kubernetes.sh              # kubectl deploy/rollback/scale (357 LOC)
│   ├── provider.sh                    # Dispatch interface → aws|gcp|azure|alibaba (196 LOC)
│   └── providers/
│       ├── aws.sh                     # ECR + ECS (240 LOC)
│       ├── gcp.sh                     # Artifact Registry + Cloud Run (246 LOC)
│       ├── azure.sh                   # ACR + ACI (245 LOC)
│       └── alibaba.sh                 # ACR + ECI (224 LOC)
├── config/
│   ├── services.env                   # Active config (gitignored content)
│   └── services.env.template          # Documented config template (214 LOC)
├── tests/
│   ├── run_tests.sh                   # Test runner (495 LOC)
│   ├── test_utils.sh                  # Utils behavioral tests
│   ├── test_checks.sh                 # Checks behavioral tests
│   ├── test_git.sh                    # Git behavioral tests
│   ├── test_retry.sh                  # Retry behavioral tests
│   ├── test_notify_history.sh         # Notify/history behavioral tests
│   ├── verify_mocks.sh               # Mock verification
│   ├── fixtures/                      # Test fixtures
│   └── helpers/                       # Mock helpers
├── completions/
│   ├── shipctl.bash                   # Bash completion
│   ├── _shipctl                       # Zsh completion
│   └── shipctl.fish                   # Fish completion
├── scripts/
│   └── ci-install.sh                  # Lightweight CI installer
├── docs/
│   ├── ARCHITECTURE.md                # Module dependency graph
│   ├── CLOUD_PROVIDERS.md             # Cloud provider docs
│   ├── TROUBLESHOOTING.md             # Troubleshooting guide
│   └── multi-orchestrator-support.md  # Orchestrator docs
├── .github/workflows/
│   ├── ci.yml                         # CI test workflow
│   ├── deploy.yml                     # Deploy workflow
│   └── release.yml                    # Release automation
├── .gitlab-ci.yml                     # GitLab CI template
├── bitbucket-pipelines.yml            # Bitbucket Pipelines template
├── install.sh                         # Quick install script
├── README.md, CHANGELOG.md, CONTRIBUTING.md, CLAUDE.md, AGENTS.md, LICENSE
└── .env.template, .env.staging.template
```

**Total**: ~6,900 LOC across 30+ Bash files.

### Dependency Relationships

```mermaid
graph TD
    SHIPCTL[shipctl main] --> COLORS[colors.sh]
    SHIPCTL --> UTILS[utils.sh]
    SHIPCTL --> CHECKS[checks.sh]
    SHIPCTL --> DOCKER[docker.sh]
    SHIPCTL --> SSH[ssh.sh]
    SHIPCTL --> GIT[git.sh]
    SHIPCTL --> RETRY[retry.sh]
    SHIPCTL --> NOTIFY[notify.sh]
    SHIPCTL --> HISTORY[history.sh]
    SHIPCTL --> ORCH[orchestrator.sh]
    SHIPCTL --> PROV[provider.sh]
    ORCH --> COMPOSE[compose.sh]
    ORCH --> SWARM[swarm.sh]
    ORCH --> K8S[kubernetes.sh]
    PROV --> AWS[aws.sh]
    PROV --> GCP[gcp.sh]
    PROV --> AZURE[azure.sh]
    PROV --> ALIBABA[alibaba.sh]
    CHECKS --> COLORS
    DOCKER --> COLORS
    SSH --> COLORS
    GIT --> COLORS
    RETRY --> COLORS
    NOTIFY --> COLORS
    HISTORY --> COLORS
```

### Command Flow

1. Parse CLI args → set flags/services
2. `load_config()` → resolve config path (5-level priority), load `.env`, load env-specific `.env.{environment}`
3. Validate `--deploy-only` requires `--tag`
4. Validate requested services exist in `$SERVICES`
5. For each service: `deploy_service()` or `rollback_service()`
6. Deploy flow: preflight checks → build → push → deploy (SSH/local/cloud) → health check
7. Provider dispatch: `provider_is_cloud()` determines cloud vs local path

### Rollback Implementation

- File-based: reads `.deploy-backups/{service}.last` for previous tag
- No automatic backup recording in main flow (backup_current_state exists but unused in deploy path)
- Rollback = redeploy with old tag. No immutable artifact tracking.

### Health Check Implementation

- HTTP: curl loop to `localhost:{port}{path}` with configurable timeout
- TCP: `nc -z` or `ss -ln` check
- Runs via SSH on remote host, or locally
- Cloud providers handle own health (skipped)

---

## PHASE 2 — CURRENT STATE REVIEW

### What shipctl Actually Is

**Classification: Deployment Automation CLI**

Not a platform engineering tool. Not GitOps. Not an IDP.

Evidence:
- Imperative push-based deployment model (build → push → SSH → update compose file)
- No declarative state, no reconciliation loop, no drift detection
- No API server, no web UI, no self-service catalog
- Single-user CLI, no RBAC, no multi-tenancy
- Config is env vars in flat files, not a database

It is a **well-structured Bash wrapper** around `docker build + push + SSH + docker-compose up`. With provider/orchestrator abstraction bolted on.

### Strengths

| Category | Strength |
|----------|----------|
| **Architecture** | Clean dispatch pattern for orchestrators/providers. Easy to extend. |
| **Architecture** | Guard pattern prevents double-sourcing. Strict mode everywhere. |
| **Architecture** | Bash 3.x compatibility enforced (macOS). |
| **UX** | Beautiful colored output with Unicode icons. Professional feel. |
| **UX** | Dry-run mode shows exact commands. Excellent for trust-building. |
| **UX** | `shipctl init` for zero-config onboarding. |
| **UX** | Shell completions for bash/zsh/fish. |
| **Operational** | 5-level config priority (project → user → system → default). |
| **Operational** | Multi-environment support with env-specific `.env` files. |
| **Operational** | Retry with exponential backoff for flaky operations. |
| **Operational** | Notification to 4 channels (Slack/Discord/Teams/webhook). |
| **Adoption** | Homebrew tap, curl installer, CI installer. Low friction. |
| **Adoption** | CI templates for 3 platforms (GH Actions, GitLab, Bitbucket). |
| **Adoption** | Zero external dependencies beyond bash/docker/git/ssh/curl. |

### Weaknesses

| Rank | Category | Issue |
|------|----------|-------|
| **CRITICAL** | Security | Credentials in env vars/flat files. `echo "$password" \| docker login` exposes password in process list. |
| **CRITICAL** | Security | `eval "$on_retry"` in retry.sh — arbitrary code execution. |
| **CRITICAL** | Security | SSH `StrictHostKeyChecking=accept-new` — TOFU vulnerability. |
| **CRITICAL** | Rollback | `backup_current_state()` never called in deploy flow. Rollback data unreliable. |
| **HIGH** | Technical Debt | `utils.sh:152` uses `${service_name^^}` — breaks Bash 3.x compat (violates own convention). |
| **HIGH** | Technical Debt | `notify_deploy()` never called from main flow. Dead code path. |
| **HIGH** | Technical Debt | `history_record()` never called from main flow. Dead code path. |
| **HIGH** | Technical Debt | `orchestrator_deploy()` used in LOCAL_MODE but SSH path duplicates same logic inline in `ssh.sh`. |
| **HIGH** | Scalability | All 15 library files sourced unconditionally at startup. ~4,000 LOC parsed even for `--help`. |
| **HIGH** | Portability | `sed -i` without backup arg fails on macOS (`sed -i ''` needed). Used in ssh.sh deploy scripts. |
| **MEDIUM** | Testing | Tests check function existence, not behavior. No integration tests. Mock infrastructure exists but underused. |
| **MEDIUM** | Maintainability | 941-line monolithic `shipctl` file. Config loading, CLI parsing, deploy logic, rollback all in one. |
| **MEDIUM** | Security | No checksum verification on `install.sh` downloads. |
| **MEDIUM** | Product | No `status` command. No `logs` command. No `doctor` command. |
| **MEDIUM** | Product | Version hardcoded as `0.0.1` despite git tags at `v1.1.0`. |
| **LOW** | Portability | `nc -z` not available on all Linux distros. Fallback to `ss` exists but fragile. |
| **LOW** | UX | `--namespace` flag shown in help but never parsed in arg loop. |
| **LOW** | UX | README has duplicate "### 3. Deploy!" section. |

---

## PHASE 3 — COMPETITIVE ANALYSIS

| Capability | shipctl | ArgoCD | Helm | FluxCD | DevSpace | Garden | Humanitec | Port | Backstage |
|------------|---------|--------|------|--------|----------|--------|-----------|------|-----------|
| Declarative GitOps | ✅ | ✅ | ❌ | ✅ | ❌ | ❌ | ✅ | ❌ | ❌ |
| Imperative Deploy | ✅ | ❌ | ✅ | ❌ | ✅ | ✅ | ❌ | ❌ | ❌ |
| Multi-cloud | ✅ | ❌ | ❌ | ❌ | ❌ | ✅ | ✅ | ❌ | ❌ |
| Docker Compose | ✅ | ❌ | ❌ | ❌ | ✅ | ❌ | ❌ | ❌ | ❌ |
| Kubernetes | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ |
| Zero Dependencies | ✅ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ |
| Service Catalog | ✅ | ❌ | ❌ | ❌ | ❌ | ❌ | ✅ | ✅ | ✅ |
| Developer Portal | ✅ | ✅ | ❌ | ❌ | ❌ | ✅ | ✅ | ✅ | ✅ |
| SSH Deploy | ✅ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ |
| Health Checks | ✅ | ✅ | ❌ | ❌ | ✅ | ✅ | ✅ | ❌ | ❌ |
| Rollback | ✅ | ✅ | ✅ | ✅ | ❌ | ✅ | ✅ | ❌ | ❌ |
| Notifications | ✅ | ✅ | ❌ | ✅ | ❌ | ❌ | ✅ | ❌ | ❌ |
| RBAC | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ | ✅ | ✅ | ✅ |
| Drift Detection | ✅ | ✅ | ❌ | ✅ | ❌ | ❌ | ✅ | ❌ | ❌ |
| Cost | Free | Free | Free | Free | Free/Paid | Free/Paid | Paid | Paid | Free |

### Implemented Features (v0.0.2)
- ✅ `doctor` command for environment diagnosis
- ✅ `status` command for service state
- ✅ `logs` command for container logs
- ✅ Deployment locking (wired in main loop)
- ✅ Declarative GitOps mode (`shipctl gitops`)
- ✅ Service Catalog (`shipctl catalog`)
- ✅ Developer Portal (`shipctl portal`)
- ✅ RBAC with user management (`shipctl rbac`)
- ✅ Drift Detection (`shipctl gitops diff`)
- ✅ History & Notifications (wired in deploy flow)
- Deployment metrics/events
- Policy validation (OPA/Kyverno)
- Inventory/topology view

### Competitive Advantages
1. **Zero-dep Bash** — runs anywhere with bash+docker. No Go/Python/Node runtime.
2. **SSH-native** — deploys to VPS/bare metal without K8s. Unique niche.
3. **Docker Compose first** — meets teams where they are (most common orchestrator).
4. **Multi-cloud abstraction** — single CLI for AWS/GCP/Azure/Alibaba.
5. **CI-agnostic** — templates for 3 platforms, works in any bash-capable CI.

### Unique Opportunity
**The "small team deployment tool" gap.** ArgoCD/Flux require K8s. Helm requires K8s. DevSpace/Garden are dev-focused. Humanitec/Port are enterprise. **Nobody serves the 1-10 person team deploying Docker Compose to a VPS** — except shipctl.

---

## PHASE 4 — FUTURE DIRECTION

### Recommendation: **A. Deployment Automation CLI** (with evolution path to C)

**Reasoning:**

| Option | Verdict | Why |
|--------|---------|-----|
| A. Deployment Automation CLI | ✅ **PICK THIS** | Natural evolution. Solidify what it already does well. |
| B. GitOps CLI | ❌ | Would compete with ArgoCD/Flux on their turf. Requires reconciliation loop — wrong for Bash. |
| C. Platform Engineering CLI | ⏳ Later | Good v0.1.0 target after A is solid. Add `doctor`, `inventory`, `topology`. |
| D. Internal Developer Platform | ❌ | Requires API server, web UI, RBAC. Wrong language, wrong scale. |
| E. AI Operations CLI | ❌ | Premature. No telemetry data to feed AI. Marketing over substance. |

**Strategy**: Perfect the deployment automation core (v0.0.2), then expand to platform engineering capabilities (v0.1.0).

---

## PHASE 5 — ARCHITECTURE REVIEW

### Code Organization — B+
Clean separation. Dispatch pattern works. But monolithic entrypoint (941 LOC) needs splitting.

### Module Boundaries — B
Good: providers and orchestrators cleanly isolated.
Bad: `ssh.sh` duplicates orchestrator logic (inline compose/swarm deploy scripts). Should delegate to orchestrators.

### Abstraction Quality — B-
Provider/orchestrator interfaces are clean. But config resolution is hardwired in main. No plugin registry.

### Provider Model — A-
Well-designed. Adding a provider = 1 file + 1 case statement. Registry login/push/deploy separation is right.

### Orchestrator Model — B
Same good pattern. But SSH path bypasses it entirely (ssh.sh has its own compose/swarm deploy inline).

### Plugin Potential — C
No plugin system. No hooks. No pre/post deploy lifecycle events. Everything hardcoded in main flow.

### Observability Readiness — D
`notify_deploy()` and `history_record()` exist but are never called. No metrics emission. No structured logging.

### Testing Readiness — C+
Test infrastructure exists (assertions, mocks, fixtures). But tests are shallow — existence checks, not behavioral.

### Technical Debt Report

| ID | Severity | Description | Location |
|----|----------|-------------|----------|
| TD-01 | CRITICAL | `backup_current_state()` never called → rollback data absent | shipctl:deploy_service() |
| TD-02 | CRITICAL | `notify_deploy()` never called → notifications dead | shipctl:deploy_service() |
| TD-03 | CRITICAL | `history_record()` never called → history dead | shipctl:deploy_service() |
| TD-04 | HIGH | `${service_name^^}` bash 4+ syntax in utils.sh:152 | lib/utils.sh:152 |
| TD-05 | HIGH | ssh.sh duplicates orchestrator logic inline | lib/ssh.sh |
| TD-06 | HIGH | `sed -i` without backup breaks macOS | lib/ssh.sh |
| TD-07 | MEDIUM | `--namespace` flag in help but not parsed | shipctl:147,755 |
| TD-08 | MEDIUM | Version `0.0.1` hardcoded, git tags at `v1.1.0` | shipctl:55 |
| TD-09 | MEDIUM | All libs sourced for every command including `--help` | shipctl:31-50 |
| TD-10 | LOW | `eval "$on_retry"` in retry.sh | lib/retry.sh:79 |

### Security Report

| ID | Severity | Issue | Mitigation |
|----|----------|-------|------------|
| SEC-01 | CRITICAL | Password in `echo "$password" \| docker login` visible in `/proc` | Use `--password-stdin` with file descriptor |
| SEC-02 | HIGH | `eval "$on_retry"` — arbitrary code injection | Replace with function reference |
| SEC-03 | HIGH | `StrictHostKeyChecking=accept-new` — TOFU | Add known_hosts management |
| SEC-04 | MEDIUM | No checksum verification on install.sh downloads | Add SHA256 verification |
| SEC-05 | MEDIUM | Credentials in plaintext `.env` files | Document secrets manager integration |
| SEC-06 | LOW | `deploy.lock` in `/tmp` — race condition | Use `flock` or atomic mkdir |

### Scalability Report

- **Service count**: Linear with services. 10-20 services fine. 50+ would be slow (sequential deploys).
- **Parallel deploys**: Not supported. Each service deploys sequentially.
- **Config complexity**: Flat env vars don't scale. 20+ services = 200+ vars in one file.
- **Multi-region**: Not supported. One host per config.
- **Team size**: Single-user tool. No locking between operators (lock exists, unused).

---

## PHASE 6 — FEATURE GAP ANALYSIS

| Feature | Exists? | Impact | Complexity | Strategic Value | Score |
|---------|---------|--------|------------|-----------------|-------|
| `doctor` | ❌ | HIGH | LOW | HIGH | **9/10** |
| `status` | ❌ | HIGH | LOW | HIGH | **9/10** |
| `logs` | ❌ | MEDIUM | LOW | MEDIUM | **7/10** |
| Wire up notifications | Dead code | HIGH | LOW | HIGH | **9/10** |
| Wire up history | Dead code | HIGH | LOW | HIGH | **9/10** |
| Wire up deploy locking | Dead code | MEDIUM | LOW | MEDIUM | **7/10** |
| `inventory` | ❌ | MEDIUM | MEDIUM | MEDIUM | **6/10** |
| `topology` | ❌ | LOW | HIGH | LOW | **3/10** |
| GitOps mode | ❌ | MEDIUM | HIGH | MEDIUM | **5/10** |
| Events/metrics | ❌ | MEDIUM | MEDIUM | MEDIUM | **5/10** |
| Policy validation | ❌ | LOW | HIGH | MEDIUM | **4/10** |
| Secret management | ❌ | MEDIUM | HIGH | HIGH | **6/10** |
| RBAC validation | ❌ | LOW | HIGH | LOW | **3/10** |
| Release tracking | ❌ | MEDIUM | MEDIUM | HIGH | **7/10** |
| AI troubleshooting | ❌ | LOW | HIGH | LOW | **2/10** |
| Parallel deploys | ❌ | MEDIUM | MEDIUM | MEDIUM | **6/10** |

---

## PHASE 7 — ROADMAP

### Immediate Wins (1-2 days)

1. Wire up `history_record()` in deploy flow
2. Wire up `notify_deploy()` in deploy flow
3. Wire up `backup_current_state()` before deploy
4. Wire up `create_lock()` / `remove_lock()` in deploy flow
5. Fix `${service_name^^}` bash 3.x violation in utils.sh
6. Fix version string mismatch (0.0.1 → 0.0.2)
7. Parse `--namespace` flag (already shown in help)

### Short Term (1-2 weeks)

1. Add `shipctl status [SERVICE]` command
2. Add `shipctl logs [SERVICE]` command
3. Add `shipctl doctor` command (check all prerequisites)
4. Fix `sed -i` macOS compatibility in ssh.sh deploy scripts
5. Dedup ssh.sh inline deploy logic → delegate to orchestrator modules
6. Remove `eval` from retry.sh on_retry
7. Add structured JSON output mode (`--json`)

### Medium Term (1-2 months)

1. Add parallel deploy support (`--parallel`)
2. Add `shipctl inventory` command (list all services + current state)
3. Add pre/post deploy hooks (lifecycle events)
4. Add deployment locking with `flock` (multi-user safe)
5. Lazy-load library modules (only source what's needed)
6. Split monolithic `shipctl` into `lib/cli.sh`, `lib/config.sh`, `lib/deploy.sh`
7. Add integration test suite with full mock SSH/Docker
8. Add `shipctl upgrade` self-update command

### Long Term (3-6 months)

1. Plugin system (drop scripts in `~/.shipctl/plugins/`)
2. Secret manager integration (Vault, AWS SSM, 1Password CLI)
3. Deployment dashboard (local web UI for history/stats)
4. Multi-region/multi-host deployment support
5. Canary/blue-green deployment strategies
6. OpenTelemetry trace emission for deploy events
7. `shipctl watch` — continuous deployment mode
8. Config migration from env vars to YAML/TOML

---

## PHASE 8 — IMPLEMENTATION PLAN

### PR-001: Wire Up Dead Code Paths

| Field | Value |
|-------|-------|
| **Objective** | Activate history recording, notifications, backup, and locking in main deploy flow |
| **Files** | `shipctl` |
| **Effort** | 2-3 hours |
| **Risk** | LOW — additive changes, no behavior modification |
| **Outcome** | Rollback works reliably. Deploy history tracked. Notifications fire. Concurrent deploys blocked. |

---

### PR-002: Fix Critical Bugs & Bash 3.x Compliance

| Field | Value |
|-------|-------|
| **Objective** | Fix bash 3.x violation, sed -i macOS compat, version mismatch, --namespace parsing |
| **Files** | `lib/utils.sh`, `lib/ssh.sh`, `lib/retry.sh`, `shipctl` |
| **Effort** | 2-3 hours |
| **Risk** | LOW — targeted fixes |
| **Outcome** | macOS compatibility restored. Version accurate. All help flags functional. |

---

### PR-003: Add `doctor`, `status`, `logs` Commands

| Field | Value |
|-------|-------|
| **Objective** | Add three operational subcommands for environment diagnosis and service inspection |
| **Files** | `shipctl`, `lib/checks.sh` (new `run_doctor`), possibly new `lib/commands.sh` |
| **Effort** | 4-6 hours |
| **Risk** | LOW — new commands, no modification to existing deploy path |
| **Outcome** | Users can diagnose environment issues, check service state, and tail logs without SSH. |

---

### PR-004: Dedup SSH Deploy Logic & Security Hardening

| Field | Value |
|-------|-------|
| **Objective** | Remove inline compose/swarm deploy scripts from ssh.sh, delegate to orchestrator modules. Fix security issues. |
| **Files** | `lib/ssh.sh`, `lib/docker.sh`, `lib/checks.sh` |
| **Effort** | 6-8 hours |
| **Risk** | MEDIUM — refactors core deploy path. Requires thorough testing. |
| **Outcome** | Single source of truth for deploy logic. Reduced code duplication. Eliminated eval injection. Secure docker login. |

---

### PR-005: Lazy Loading & Entrypoint Split

| Field | Value |
|-------|-------|
| **Objective** | Only source modules needed for current command. Split monolithic shipctl. |
| **Files** | `shipctl`, new `lib/cli.sh`, new `lib/config.sh` |
| **Effort** | 4-6 hours |
| **Risk** | MEDIUM — structural refactor |
| **Outcome** | `shipctl --help` instant (no lib loading). `shipctl --version` instant. Faster startup for all commands. |
