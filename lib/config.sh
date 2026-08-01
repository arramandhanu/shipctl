#!/usr/bin/env bash
#==============================================================================
# CONFIG.SH - Unified shipctl.yaml Configuration System
#
# Auto-detection priority:
# 1. /etc/shipctl/default.yaml - System-wide defaults (for org)
# 2. ~/.config/shipctl/default.yaml - User defaults
# 3. ./shipctl.yaml - Project config (overrides defaults)
# 4. Auto-detect docker-compose.yml anywhere in project
#
#==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/colors.sh"

# Config locations
readonly SYSTEM_CONFIG="/etc/shipctl/default.yaml"
readonly USER_CONFIG="${HOME}/.config/shipctl/default.yaml"
readonly PROJECT_CONFIG_FILES=("shipctl.yaml" "shipctl.yml" ".shipctl.yaml" ".shipctl.yml")

# State
SHIPPCTL_CONFIG_FILE=""
SHIPPCTL_CONFIG_DATA=""
SHIPPCTL_PROJECT_ROOT=""

#------------------------------------------------------------------------------
# Find project root (where .git or docker-compose is)
#------------------------------------------------------------------------------
find_project_root() {
    local start_dir="${1:-$PWD}"

    # Walk up looking for indicators
    local dir="$start_dir"
    while [[ "$dir" != "/" && -n "$dir" ]]; do
        # Found .git = project root
        [[ -d "$dir/.git" ]] && echo "$dir" && return 0

        # Found docker-compose.yml = this directory
        if [[ -f "$dir/docker-compose.yml" ]] || [[ -f "$dir/docker-compose.yaml" ]]; then
            echo "$dir" && return 0
        fi

        # Found shipctl.yaml = project root
        for f in "${PROJECT_CONFIG_FILES[@]}"; do
            [[ -f "$dir/$f" ]] && echo "$dir" && return 0
        done

        dir="${dir%/*}"
    done

    # Default to current directory
    echo "$start_dir"
}

#------------------------------------------------------------------------------
# Auto-detect docker-compose file
#------------------------------------------------------------------------------
detect_compose_file() {
    local search_dir="${1:-$PWD}"

    if [[ -f "$search_dir/docker-compose.yml" ]]; then
        echo "$search_dir/docker-compose.yml"
        return 0
    fi
    if [[ -f "$search_dir/docker-compose.yaml" ]]; then
        echo "$search_dir/docker-compose.yaml"
        return 0
    fi

    # Search parent directories
    local dir="$search_dir"
    while [[ "$dir" != "/" && -n "$dir" ]]; do
        if [[ -f "$dir/docker-compose.yml" ]]; then
            echo "$dir/docker-compose.yml"
            return 0
        fi
        if [[ -f "$dir/docker-compose.yaml" ]]; then
            echo "$dir/docker-compose.yaml"
            return 0
        fi
        dir="${dir%/*}"
    done

    return 1
}

#------------------------------------------------------------------------------
# Auto-detect services from docker-compose.yml
#------------------------------------------------------------------------------
detect_services() {
    local compose_file="$1"

    if [[ ! -f "$compose_file" ]]; then
        return 1
    fi

    # Extract service names (lines that start with spaces + name + :)
    grep -E "^  [a-zA-Z][a-zA-Z0-9_-]+:" "$compose_file" 2>/dev/null | \
        sed 's/:$//' | \
        sed 's/^  //' | \
        grep -v "^\s*#" | \
        sort -u
}

#------------------------------------------------------------------------------
# Auto-detect Dockerfiles in subdirectories
#------------------------------------------------------------------------------
detect_dockerfiles() {
    local search_dir="${1:-$PWD}"
    local services=()

    for dir in "$search_dir"/*/; do
        [[ ! -d "$dir" ]] && continue
        local name="${dir%/}"

        # Skip common non-service directories
        [[ "$name" == *"node_modules"* ]] && continue
        [[ "$name" == *".git"* ]] && continue
        [[ "$name" == *"test"* ]] && continue
        [[ "$name" == *"docs"* ]] && continue

        # Check for Dockerfile
        if [[ -f "${dir}Dockerfile" ]] || [[ -f "${dir}dockerfile" ]]; then
            services+=("${name##*/}")
        fi
    done

    printf '%s\n' "${services[@]}"
}

#------------------------------------------------------------------------------
# Load and merge configs
#------------------------------------------------------------------------------
config_load() {
    local project_config="${1:-}"

    # Find project root
    SHIPPCTL_PROJECT_ROOT="$(find_project_root)"

    # Load system config (if exists)
    local system_data=""
    if [[ -f "$SYSTEM_CONFIG" ]]; then
        system_data=$(cat "$SYSTEM_CONFIG")
    fi

    # Load user config (if exists)
    local user_data=""
    if [[ -f "$USER_CONFIG" ]]; then
        user_data=$(cat "$USER_CONFIG")
    fi

    # Load project config (if exists)
    local project_data=""
    if [[ -n "$project_config" ]] && [[ -f "$project_config" ]]; then
        project_data=$(cat "$project_config")
        SHIPPCTL_CONFIG_FILE="$project_config"
    else
        # Search for project config
        for dir in "$SHIPPCTL_PROJECT_ROOT" "${SHIPPCTL_PROJECT_ROOT%/*}"; do
            [[ ! -d "$dir" ]] && continue
            for f in "${PROJECT_CONFIG_FILES[@]}"; do
                if [[ -f "$dir/$f" ]]; then
                    project_data=$(cat "$dir/$f")
                    SHIPPCTL_CONFIG_FILE="$dir/$f"
                    break 2
                fi
            done
        done
    fi

    # Merge configs: system < user < project (project wins)
    SHIPPCTL_CONFIG_DATA="$system_data"

    # Add user config (append/override)
    if [[ -n "$user_data" ]]; then
        SHIPPCTL_CONFIG_DATA="${SHIPPCTL_CONFIG_DATA}"$'\n'"${user_data}"
    fi

    # Add project config (override everything)
    if [[ -n "$project_data" ]]; then
        SHIPPCTL_CONFIG_DATA="${SHIPPCTL_CONFIG_DATA}"$'\n'"${project_data}"
    fi

    return 0
}

#------------------------------------------------------------------------------
# Parse YAML (simple key: value)
#------------------------------------------------------------------------------
yaml_get() {
    local key="$1"
    local data="${2:-$SHIPPCTL_CONFIG_DATA}"

    # Split key by dots
    local parts
    IFS='.' read -ra parts <<< "$key"

    local current="$data"
    for part in "${parts[@]}"; do
        local value
        value=$(echo "$current" | grep -E "^${part}[[:space:]]*[:|]" 2>/dev/null | head -1 | \
                 sed 's/^[^:]*:[[:space:]]*//' | tr -d '"' | tr -d "'" | xargs)
        if [[ -n "$value" ]]; then
            current="$value"
        else
            echo ""
            return 1
        fi
    done

    echo "$current"
}

#------------------------------------------------------------------------------
# Get config value with fallback to auto-detection
#------------------------------------------------------------------------------
config_get_project() {
    local val
    val=$(yaml_get "project")
    [[ -n "$val" ]] && echo "$val" && return

    # Fallback to directory name
    echo "${SHIPPCTL_PROJECT_ROOT##*/}"
}

config_get_version() {
    yaml_get "version"
}

config_get_deploy_method() {
    yaml_get "deploy.method" || echo "local"
}

config_get_compose_dir() {
    local val
    val=$(yaml_get "deploy.compose_dir")
    if [[ -n "$val" ]]; then
        echo "$val"
    else
        # Auto-detect
        local compose_file
        compose_file=$(detect_compose_file "$SHIPPCTL_PROJECT_ROOT")
        if [[ -n "$compose_file" ]]; then
            echo "${compose_file%/*}"
        else
            echo "."
        fi
    fi
}

config_get_orchestrator() {
    yaml_get "deploy.orchestrator" || echo "compose"
}

config_get_namespace() {
    yaml_get "deploy.namespace"
}

config_get_stack() {
    yaml_get "deploy.stack"
}

config_get_provider() {
    yaml_get "deploy.provider"
}

config_get_cluster() {
    yaml_get "deploy.cluster"
}

config_get_registry() {
    yaml_get "registry.url" || echo "docker.io"
}

config_get_registry_username() {
    yaml_get "registry.username"
}

config_get_remote_host() {
    yaml_get "deploy.remote.host"
}

config_get_remote_user() {
    yaml_get "deploy.remote.user" || echo "root"
}

config_get_ssh_key() {
    yaml_get "deploy.remote.ssh_key"
}

#------------------------------------------------------------------------------
# Get services (from config or auto-detect)
#------------------------------------------------------------------------------
config_get_services() {
    # Check config for explicit services
    local yaml_services
    yaml_services=$(yaml_get "services")

    if [[ -n "$yaml_services" && "$yaml_services" != "null" && "$yaml_services" != "[]" ]]; then
        # Parse from YAML services section
        echo "$SHIPPCTL_CONFIG_DATA" | grep -E "^  - " | sed 's/^  - //' | tr -d '"' | xargs
        return 0
    fi

    # Auto-detect from docker-compose
    local compose_dir
    compose_dir=$(config_get_compose_dir)

    if [[ -n "$compose_dir" ]] && [[ -f "${compose_dir}/docker-compose.yml" ]]; then
        detect_services "${compose_dir}/docker-compose.yml"
        return 0
    fi

    # Auto-detect Dockerfiles
    detect_dockerfiles "$SHIPPCTL_PROJECT_ROOT"
}

#------------------------------------------------------------------------------
# Get service-specific config
#------------------------------------------------------------------------------
config_get_service_dir() {
    local service="$1"
    local dir

    dir=$(yaml_get "services.${service}.directory")
    if [[ -z "$dir" ]]; then
        # Try find Dockerfile in subdirectories
        if [[ -f "$SHIPPCTL_PROJECT_ROOT/${service}/Dockerfile" ]] || \
           [[ -f "$SHIPPCTL_PROJECT_ROOT/${service}/dockerfile" ]]; then
            dir="./${service}"
        else
            dir="."
        fi
    fi
    echo "$dir"
}

config_get_service_image() {
    local service="$1"
    yaml_get "services.${service}.image"
}

#------------------------------------------------------------------------------
# Export config as environment variables
#------------------------------------------------------------------------------
config_export_env() {
    export SHIPPCTL_PROJECT_ROOT="$SHIPPCTL_PROJECT_ROOT"
    export SHIPPCTL_CONFIG_FILE="$SHIPPCTL_CONFIG_FILE"
    export SHIPPCTL_PROJECT="$(config_get_project)"
    export SHIPPCTL_ORCHESTRATOR="$(config_get_orchestrator)"
    export SHIPPCTL_COMPOSE_DIR="$(config_get_compose_dir)"
    export DOCKER_REGISTRY="$(config_get_registry)"
    export DOCKER_REGISTRY_USERNAME="$(config_get_registry_username)"
}

#------------------------------------------------------------------------------
# Validate config
#------------------------------------------------------------------------------
config_validate() {
    local errors=0

    local services
    services=$(config_get_services)
    if [[ -z "$services" ]]; then
        log_warn "No services found (create docker-compose.yml or add services to shipctl.yaml)"
    fi

    return $errors
}
