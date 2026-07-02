#!/usr/bin/env bash
#==============================================================================
# SECRETS.SH - Secrets Management
#
# Supports multiple secrets backends:
# - Environment variables (fallback)
# - .env files
# - HashiCorp Vault
# - AWS Secrets Manager
#
# Usage:
#   secrets_load          # Load secrets into environment
#   secrets_get <key>     # Get a secret value
#   secrets_set <key> <value>  # Set a secret (env only)
#
#==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/colors.sh"

# Secrets configuration
SECRETS_PROVIDER="${SECRETS_PROVIDER:-env}"  # env, vault, aws
SECRETS_DIR="${HOME}/.shipctl/secrets"

#------------------------------------------------------------------------------
# Initialize secrets
#------------------------------------------------------------------------------
secrets_init() {
    if [[ ! -d "$SECRETS_DIR" ]]; then
        mkdir -p "$SECRETS_DIR"
    fi
}

#------------------------------------------------------------------------------
# Load secrets from environment (.env files)
#------------------------------------------------------------------------------
secrets_load_env() {
    local env_file="${1:-.env}"

    if [[ ! -f "$env_file" ]]; then
        return 1
    fi

    log_info "Loading secrets from $env_file"

    while IFS= read -r line || [[ -n "$line" ]]; do
        # Skip comments and empty lines
        [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue

        # Parse KEY=value
        if [[ "$line" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; then
            local key="${line%%=*}"
            local value="${line#*=}"

            # Remove quotes
            value="${value#\"}"
            value="${value%\"}"
            value="${value#'}"
            value="${value%'}"

            # Export
            export "$key=$value"
        fi
    done < "$env_file"

    return 0
}

#------------------------------------------------------------------------------
# Get secret from HashiCorp Vault
#------------------------------------------------------------------------------
secrets_get_vault() {
    local path="$1"
    local key="${2:-}"

    if ! command -v vault &>/dev/null; then
        log_error "Vault CLI not found. Install from https://vaultproject.io"
        return 1
    fi

    if [[ -z "$VAULT_ADDR" ]]; then
        log_error "VAULT_ADDR not set"
        return 1
    fi

    if [[ -n "$key" ]]; then
        vault kv get -field="$key" "$path" 2>/dev/null
    else
        vault kv get "$path" 2>/dev/null
    fi
}

#------------------------------------------------------------------------------
# Get secret from AWS Secrets Manager
#------------------------------------------------------------------------------
secrets_get_aws() {
    local secret_name="$1"
    local key="${2:-}"

    if ! command -v aws &>/dev/null; then
        log_error "AWS CLI not found"
        return 1
    fi

    if [[ -n "$key" ]]; then
        aws secretsmanager get-secret-value \
            --secret-id "$secret_name" \
            --query "SecretString" \
            --output text 2>/dev/null | \
            grep -o "\"${key}\":\"[^\"]*\"" | \
            cut -d'"' -f4
    else
        aws secretsmanager get-secret-value \
            --secret-id "$secret_name" \
            --query "SecretString" \
            --output text 2>/dev/null
    fi
}

#------------------------------------------------------------------------------
# Get secret (generic dispatcher)
#------------------------------------------------------------------------------
secrets_get() {
    local key="$1"

    case "$SECRETS_PROVIDER" in
        vault)
            secrets_get_vault "$VAULT_SECRET_PATH" "$key"
            ;;
        aws)
            secrets_get_aws "$AWS_SECRET_NAME" "$key"
            ;;
        *)
            # Fall back to environment
            echo "${!key}" 2>/dev/null
            ;;
    esac
}

#------------------------------------------------------------------------------
# Load all secrets
#------------------------------------------------------------------------------
secrets_load() {
    secrets_init

    # Try .env files first
    for env_file in ".env" ".env.${ENVIRONMENT:-production}" ".env.local"; do
        secrets_load_env "$env_file" && break
    done

    # For other providers, set up environment
    case "$SECRETS_PROVIDER" in
        vault)
            log_info "Vault secrets enabled"
            if [[ -z "$VAULT_ADDR" ]]; then
                log_warn "VAULT_ADDR not set - Vault secrets not available"
            fi
            ;;
        aws)
            log_info "AWS Secrets Manager enabled"
            if ! command -v aws &>/dev/null; then
                log_warn "AWS CLI not found - AWS secrets not available"
            fi
            ;;
    esac
}

#------------------------------------------------------------------------------
# List available secret keys (from .env files)
#------------------------------------------------------------------------------
secrets_list() {
    local env_file="${1:-.env}"

    if [[ ! -f "$env_file" ]]; then
        echo "No .env file found"
        return 1
    fi

    echo ""
    echo "Available secrets in $env_file:"
    echo "─────────────────────────────────────"

    grep -E "^[A-Za-z_][A-Za-z0-9_]*=" "$env_file" | while read -r line; do
        local key="${line%%=*}"
        local value="${line#*=}"

        # Mask sensitive values
        local masked="${value:0:4}..."
        if [[ "$key" =~ (PASSWORD|TOKEN|SECRET|KEY|PRIVATE) ]]; then
            echo -e "  ${CYAN}${key}${RESET} = ${RED}${masked}${RESET} ***"
        else
            echo -e "  ${CYAN}${key}${RESET} = ${value}"
        fi
    done

    echo ""
}

#------------------------------------------------------------------------------
# Check if secrets are configured
#------------------------------------------------------------------------------
secrets_check() {
    local errors=0

    # Check for Docker registry credentials
    if [[ -z "${DOCKER_REGISTRY_PASSWORD:-}" ]]; then
        if [[ -f ".env" ]] && grep -q "DOCKER_REGISTRY_PASSWORD" .env 2>/dev/null; then
            secrets_load_env ".env"
        fi
    fi

    if [[ -z "${DOCKER_REGISTRY_PASSWORD:-}" ]]; then
        log_warn "Docker registry password not configured"
        echo "  Set DOCKER_REGISTRY_PASSWORD in .env or environment"
        ((errors++)) || true
    fi

    return $errors
}

#------------------------------------------------------------------------------
# Generate .env template
#------------------------------------------------------------------------------
secrets_generate_template() {
    local output="${1:-.env.example}"

    cat > "$output" <<'EOF'
# shipctl - Environment Variables
# Copy this to .env and fill in your values

# ===========================================
# CONTAINER REGISTRY (Required)
# ===========================================
DOCKER_REGISTRY_PASSWORD=your-password-or-token

# ===========================================
# SSH (for remote deployment)
# ===========================================
# SSH_KEY=~/.ssh/id_rsa

# ===========================================
# AWS (for AWS ECR deployments)
# ===========================================
# AWS_ACCESS_KEY_ID=your-access-key
# AWS_SECRET_ACCESS_KEY=your-secret-key
# AWS_REGION=us-east-1

# ===========================================
# GCP (for GCR/Cloud Run deployments)
# ===========================================
# GCP_PROJECT_ID=your-project-id
# GOOGLE_APPLICATION_CREDENTIALS=~/.config/gcloud/application_credentials.json

# ===========================================
# AZURE (for ACR deployments)
# ===========================================
# AZURE_SUBSCRIPTION_ID=your-subscription-id
# AZURE_TENANT_ID=your-tenant-id
# AZURE_CLIENT_ID=your-client-id
# AZURE_CLIENT_SECRET=your-client-secret

# ===========================================
# VAULT (for HashiCorp Vault secrets)
# ===========================================
# VAULT_ADDR=https://vault.example.com:8200
# VAULT_TOKEN=your-vault-token
# VAULT_SECRET_PATH=secret/deploy
# SECRETS_PROVIDER=vault
EOF

    log_success "Generated: $output"
}
