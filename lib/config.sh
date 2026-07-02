#!/usr/bin/env bash
#==============================================================================
# CONFIG.SH - Unified shipctl.yaml Configuration System
#
# Replaces the old deploy.env + .env system with a single, opinionated
# configuration file that supports:
# - Auto-detection from docker-compose.yml
# - Environment-specific overrides
# - Sensible defaults
#
#==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/colors.sh"

# Default config locations (in order of priority)
readonly CONFIG_FILES=(
    "shipctl.yaml"
    "shipctl.yml"
    ".shipctl.yaml"
    ".shipctl.yml"
)

# Global config state
SHIPPCTL_CONFIG_FILE=""
SHIPPCTL_CONFIG_DATA=""

#------------------------------------------------------------------------------
# Parse YAML (lightweight, no jq dependency)
#------------------------------------------------------------------------------
yaml_get() {
    local key="$1"
    local data="${2:-$SHIPPCTL_CONFIG_DATA}"

    # Simple key lookup (supports: "services.frontend.image")
    local parts
    IFS='.' read -ra parts <<< "$key"

    local current="$data"
    for part in "${parts[@]}"; do
        # Extract value for this key
        local value
        value=$(echo "$current" | grep -E "^${part}[[:space:]]*[:|]" 2>/dev/null | head -1 | sed 's/^[^:]*:[[:space:]]*//' | tr -d '"' | tr -d "'" | xargs)
        if [[ -n "$value" ]]; then
            current="$value"
        else
            echo ""
            return 1
        fi
    done

    echo "$current"
}

yaml_get_array() {
    local key="$1"
    local indent="${2:-}"
    local data="${3:-$SHIPPCTL_CONFIG_DATA}"

    # Get lines under this key
    echo "$data" | grep -E "^${indent}${key}:" -A 100 2>/dev/null | grep -E "^${indent}  - " | sed "s/^${indent}  - //" | tr -d '"' | tr -d "'" | xargs
}

#------------------------------------------------------------------------------
# Resolve config file path
#------------------------------------------------------------------------------
config_resolve() {
    local search_dirs=(
        "${DEPLOY_ROOT}"
        "${PWD}"
        "${HOME}/.config/shipctl"
        "/etc/shipctl"
    )

    for dir in "${search_dirs[@]}"; do
        [[ ! -d "$dir" ]] && continue

        for file in "${CONFIG_FILES[@]}"; do
            local path="${dir}/${file}"
            if [[ -f "$path" ]]; then
                echo "$path"
                return 0
            fi
        done
    done

    return 1
}

#------------------------------------------------------------------------------
# Load config from YAML file
#------------------------------------------------------------------------------
config_load() {
    local config_file="${1:-}"

    # Resolve if not provided
    if [[ -z "$config_file" ]]; then
        config_file=$(config_resolve)
        [[ -z "$config_file" ]] && return 1
    fi

    if [[ ! -f "$config_file" ]]; then
        log_error "Config file not found: $config_file"
        return 1
    fi

    # Normalize YAML to key: value format for parsing
    local normalized
    normalized=$(cat "$config_file" | \
        sed 's/^  /\x00/g' | \
        tr '\n' '|' | \
        sed 's/|  /|  /g' | \
        sed 's/|/\n/g' | \
        sed '/^[[:space:]]*#/d' | \
        sed '/^[[:space:]]*$/d' | \
        tr -d '\r')

    SHIPPCTL_CONFIG_FILE="$config_file"
    SHIPPCTL_CONFIG_DATA="$normalized"

    log_info "Loaded config: $config_file"
    return 0
}

#------------------------------------------------------------------------------
# Get project metadata
#------------------------------------------------------------------------------
config_get_project() {
    echo "$(yaml_get "project" "$SHIPPCTL_CONFIG_DATA")"
}

config_get_version() {
    echo "$(yaml_get "version" "$SHIPPCTL_CONFIG_DATA")"
}

#------------------------------------------------------------------------------
# Get deployment target settings
#------------------------------------------------------------------------------
config_get_deploy_method() {
    echo "$(yaml_get "deploy.method" "$SHIPPCTL_CONFIG_DATA")"
}

config_get_remote_host() {
    echo "$(yaml_get "deploy.remote.host" "$SHIPPCTL_CONFIG_DATA")"
}

config_get_remote_user() {
    echo "$(yaml_get "deploy.remote.user" "$SHIPPCTL_CONFIG_DATA")"
}

config_get_ssh_key() {
    echo "$(yaml_get "deploy.remote.ssh_key" "$SHIPPCTL_CONFIG_DATA")"
}

config_get_compose_dir() {
    echo "$(yaml_get "deploy.compose_dir" "$SHIPPCTL_CONFIG_DATA")"
}

#------------------------------------------------------------------------------
# Get orchestrator settings
#------------------------------------------------------------------------------
config_get_orchestrator() {
    local orch
    orch=$(yaml_get "deploy.orchestrator" "$SHIPPCTL_CONFIG_DATA")
    echo "${orch:-compose}"
}

config_get_namespace() {
    echo "$(yaml_get "deploy.namespace" "$SHIPPCTL_CONFIG_DATA")"
}

config_get_stack() {
    echo "$(yaml_get "deploy.stack" "$SHIPPCTL_CONFIG_DATA")"
}

#------------------------------------------------------------------------------
# Get cloud provider settings
#------------------------------------------------------------------------------
config_get_provider() {
    echo "$(yaml_get "deploy.provider" "$SHIPPCTL_CONFIG_DATA")"
}

config_get_cluster() {
    echo "$(yaml_get "deploy.cluster" "$SHIPPCTL_CONFIG_DATA")"
}

#------------------------------------------------------------------------------
# Get registry settings
#------------------------------------------------------------------------------
config_get_registry() {
    echo "$(yaml_get "registry.url" "$SHIPPCTL_CONFIG_DATA")"
}

config_get_registry_username() {
    echo "$(yaml_get "registry.username" "$SHIPPCTL_CONFIG_DATA")"
}

#------------------------------------------------------------------------------
# Get services
#------------------------------------------------------------------------------
config_get_services() {
    local compose_dir="${1:-$(config_get_compose_dir)}"

    # First check if services are defined in YAML
    local yaml_services
    yaml_services=$(yaml_get "services" "$SHIPPCTL_CONFIG_DATA")

    if [[ -n "$yaml_services" && "$yaml_services" != "null" ]]; then
        # Parse services from YAML
        local service_lines
        service_lines=$(echo "$SHIPPCTL_CONFIG_DATA" | grep -E "^  [a-zA-Z]" | sed 's/:$//' | xargs)

        local services=()
        while IFS= read -r svc; do
            [[ -z "$svc" ]] && continue
            services+=("$svc")
        done <<< "$service_lines"

        echo "${services[@]}"
        return 0
    fi

    # Fall back to docker-compose.yml detection
    if [[ -n "$compose_dir" ]] && [[ -f "${compose_dir}/docker-compose.yml" ]]; then
        compose_detect_services "${compose_dir}/docker-compose.yml"
    elif [[ -f "docker-compose.yml" ]]; then
        compose_detect_services "docker-compose.yml"
    elif [[ -f "docker-compose.yaml" ]]; then
        compose_detect_services "docker-compose.yaml"
    fi
}

#------------------------------------------------------------------------------
# Get single service config
#------------------------------------------------------------------------------
config_get_service_image() {
    local service="$1"
    echo "$(yaml_get "services.${service}.image" "$SHIPPCTL_CONFIG_DATA")"
}

config_get_service_dir() {
    local service="$1"
    local dir
    dir=$(yaml_get "services.${service}.directory" "$SHIPPCTL_CONFIG_DATA")
    [[ -z "$dir" ]] && dir="."
    echo "$dir"
}

config_get_service_health() {
    local service="$1"
    local health_type
    health_type=$(yaml_get "services.${service}.health.type" "$SHIPPCTL_CONFIG_DATA")
    echo "${health_type:-none}"
}

config_get_service_health_port() {
    local service="$1"
    echo "$(yaml_get "services.${service}.health.port" "$SHIPPCTL_CONFIG_DATA")"
}

config_get_service_health_path() {
    local service="$1"
    echo "$(yaml_get "services.${service}.health.path" "$SHIPPCTL_CONFIG_DATA")"
}

#------------------------------------------------------------------------------
# Auto-detect services from docker-compose.yml
#------------------------------------------------------------------------------
compose_detect_services() {
    local compose_file="$1"

    if [[ ! -f "$compose_file" ]]; then
        return 1
    fi

    # Extract service names from compose file
    grep -E "^  [a-zA-Z]" "$compose_file" 2>/dev/null | sed 's/:$//' | grep -v "^\s*#" | sort -u
}

#------------------------------------------------------------------------------
# Auto-detect service image from compose
#------------------------------------------------------------------------------
compose_detect_image() {
    local compose_file="$1"
    local service="$2"

    # Extract image for service
    sed -n "/^  ${service}:$/,/^  [a-zA-Z]/" "$compose_file" 2>/dev/null | grep "image:" | sed 's/.*image: *//' | tr -d '"' | tr -d "'" | xargs
}

#------------------------------------------------------------------------------
# Validate config has required fields
#------------------------------------------------------------------------------
config_validate() {
    local errors=0

    # Check if we have services
    local services
    services=$(config_get_services)
    if [[ -z "$services" ]]; then
        log_error "No services defined (add services to shipctl.yaml or create docker-compose.yml)"
        ((errors++)) || true
    fi

    # For remote deploy, check SSH settings
    local method
    method=$(config_get_deploy_method)
    if [[ "$method" == "ssh" ]]; then
        local host
        host=$(config_get_remote_host)
        if [[ -z "$host" ]]; then
            log_error "deploy.remote.host is required for SSH deployment"
            ((errors++)) || true
        fi
    fi

    # Check registry credentials
    local registry
    registry=$(config_get_registry)
    if [[ -n "$registry" ]]; then
        local username
        username=$(config_get_registry_username)
        if [[ -z "$username" ]]; then
            log_error "registry.username is required when registry is set"
            ((errors++)) || true
        fi
    fi

    return $errors
}

#------------------------------------------------------------------------------
# Generate example config
#------------------------------------------------------------------------------
config_generate_example() {
    cat <<'EOF'
# shipctl.yaml - Deployment Configuration
#
# Place this in your project root for automatic detection.
# Or use: shipctl --config /path/to/shipctl.yaml

# Project name (optional, for display only)
project: my-project
version: 1

# Deployment settings
deploy:
  # Deployment method: local, ssh, or cloud
  method: local

  # SSH settings (required for method: ssh)
  remote:
    host: your-server.com
    user: deploy
    ssh_key: ~/.ssh/id_rsa

  # Directory containing docker-compose.yml
  compose_dir: .

  # Orchestrator: compose, swarm, kubernetes
  orchestrator: compose

  # Cloud provider (alternative to SSH): aws, gcp, azure, alibaba
  # provider: aws
  # cluster: my-cluster

# Container registry
registry:
  url: docker.io
  username: your-dockerhub-username
  # password is loaded from DOCKER_REGISTRY_PASSWORD env var

# Services (auto-detected from docker-compose.yml if not specified)
# services:
#   - frontend
#   - backend
#   - api
EOF
}

#------------------------------------------------------------------------------
# Get all config as environment variables (for scripts)
#------------------------------------------------------------------------------
config_export_env() {
    local config_file="${1:-$SHIPPCTL_CONFIG_FILE}"

    # Export basic settings
    export SHIPPCTL_PROJECT="$(config_get_project)"
    export SHIPPCTL_ORCHESTRATOR="$(config_get_orchestrator)"
    export SHIPPCTL_PROVIDER="$(config_get_provider)"
    export SHIPPCTL_REMOTE_HOST="$(config_get_remote_host)"
    export SHIPPCTL_REMOTE_USER="$(config_get_remote_user)"
    export SHIPPCTL_COMPOSE_DIR="$(config_get_compose_dir)"

    # Export registry settings
    export DOCKER_REGISTRY="$(config_get_registry)"
    export DOCKER_REGISTRY_USERNAME="$(config_get_registry_username)"
}
