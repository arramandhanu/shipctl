<p align="center">
  <img src="https://img.shields.io/badge/version-0.8.0-blue.svg?style=for-the-badge" alt="Version">
  <img src="https://img.shields.io/badge/bash-3.2+-green.svg?style=for-the-badge&logo=gnu-bash&logoColor=white" alt="Bash">
  <img src="https://img.shields.io/badge/docker-required-2496ED.svg?style=for-the-badge&logo=docker&logoColor=white" alt="Docker">
  <img src="https://img.shields.io/badge/license-MIT-brightgreen.svg?style=for-the-badge" alt="License">
</p>

<h1 align="center">shipctl</h1>

<p align="center">
  Professional Docker Deployment Automation Tool for microservices
</p>

<p align="center">
  A unified CLI for deploying Docker-based services with GitOps, rollback history, secrets management, and multi-cloud support.
</p>

---

## Features

- **Simple Setup** - Interactive wizard or quick init
- **YAML Config** - Clean `shipctl.yaml` configuration
- **GitOps Mode** - Declarative deployments with drift detection
- **Rollback History** - Keep last 5 versions, rollback anytime
- **Parallel Deploy** - Deploy multiple services at once
- **Secrets** - env files, Vault, AWS Secrets Manager
- **Helm Support** - Native Helm chart deployments
- **Multi-Cluster** - Manage multiple Kubernetes clusters
- **Self-Diagnosis** - `shipctl doctor` tells you what's wrong

---

## Installation

### Homebrew

```bash
brew install arramandhanu/tap/shipctl
```

### Quick Install

```bash
curl -fsSL https://raw.githubusercontent.com/arramandhanu/shipctl/main/install.sh | bash
```

### Manual

```bash
git clone https://github.com/arramandhanu/shipctl.git
cd shipctl
chmod +x shipctl
sudo ln -s $(pwd)/shipctl /usr/local/bin/shipctl
```

### Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/arramandhanu/shipctl/main/uninstall.sh | bash
```

---

## Quick Start

### 1. Initialize

```bash
cd /path/to/your/project
shipctl init
```

### 2. Configure

Edit `shipctl.yaml`:

```yaml
project: my-project

deploy:
  method: local
  compose_dir: .

registry:
  url: docker.io
  username: yourusername
```

### 3. Deploy

```bash
# Show help
shipctl --help

# Self-check
shipctl doctor

# Deploy
shipctl frontend
```

---

## Usage

### Commands

```bash
shipctl setup              # Interactive setup wizard
shipctl init               # Quick init
shipctl doctor             # Self-diagnosis
shipctl dashboard          # Visual dashboard

shipctl frontend           # Deploy service
shipctl frontend backend   # Deploy multiple

shipctl status             # Show status
shipctl logs frontend     # Show logs
shipctl history           # Show deployment history

shipctl scale frontend 3   # Scale replicas

shipctl gitops init       # Initialize GitOps
shipctl gitops sync       # Sync to desired state
shipctl gitops diff       # Show drift
shipctl gitops watch      # Continuous sync

shipctl cluster           # Multi-cluster management
```

### Options

```bash
-n, --dry-run        Preview changes
-y, --yes            Skip confirmation
-t, --tag TAG        Custom image tag
-e, --env ENV        Environment (default: production)
--local              Deploy locally (no SSH)
--parallel           Parallel deployment
--watch              Watch mode (auto-deploy on git changes)
--interval SEC       Watch interval (default: 30s)
--scale N            Scale to N replicas
--rollback           Rollback to previous
--to N               Rollback to version N

# Helm
--chart CHART        Helm chart
--release NAME       Helm release name
--values FILE        Helm values file
```

### Examples

```bash
# Basic deploy
shipctl frontend

# Parallel deploy
shipctl frontend backend api --parallel

# Watch mode
shipctl frontend --watch

# Rollback
shipctl frontend --rollback
shipctl frontend --rollback --to 2

# Helm deploy
shipctl redis --chart bitnami/redis --values myvalues.yaml

# GitOps
shipctl gitops init
shipctl gitops sync --dry-run
shipctl gitops watch 60

# Kubernetes multi-cluster
shipctl cluster add prod ~/.kube/config-prod
shipctl cluster switch prod
shipctl cluster status
```

---

## Configuration

### Config Priority

1. `--config FILE` - Custom path
2. `./shipctl.yaml` - Per-project
3. `~/.config/shipctl/` - User global
4. `/etc/shipctl/` - System-wide

### shipctl.yaml Example

```yaml
project: my-project

deploy:
  method: local
  compose_dir: .
  orchestrator: compose

registry:
  url: docker.io
  username: yourusername

# services detected from docker-compose.yml
```

### Environment Variables

```bash
# Registry credentials
DOCKER_REGISTRY_PASSWORD=your-token

# SSH (for remote deploy)
SSH_KEY=~/.ssh/id_rsa
REMOTE_HOST=server.com
REMOTE_USER=deploy

# Cloud providers
AWS_REGION=us-east-1
GCP_PROJECT_ID=my-project
```

---

## Docker Compose Integration

shipctl auto-detects services from `docker-compose.yml`:

```bash
# Create compose file
cat > docker-compose.yml <<EOF
version: '3'
services:
  frontend:
    build: ./frontend
    ports:
      - "3000:3000"
  backend:
    build: ./backend
    ports:
      - "4000:4000"
EOF

# shipctl detects frontend and backend automatically
shipctl --list
shipctl frontend backend
```

---

## Secrets Management

### env files

```bash
# .env (not committed)
DOCKER_REGISTRY_PASSWORD=secret123
```

### AWS Secrets Manager

```bash
export SECRETS_PROVIDER=aws
export AWS_SECRET_NAME=my-project/secrets
```

### HashiCorp Vault

```bash
export SECRETS_PROVIDER=vault
export VAULT_ADDR=https://vault.example.com
export VAULT_TOKEN=xxx
```

---

## Testing

```bash
# Run all tests
./tests/run_tests.sh

# Syntax check
shellcheck shipctl lib/*.sh
```

---

## License

MIT
