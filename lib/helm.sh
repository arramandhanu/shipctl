#!/usr/bin/env bash
#==============================================================================
# HELM.SH - Helm Chart Deployment Support
#
# Provides native Helm chart support for Kubernetes deployments:
# - Deploy from local or remote charts
# - Value file management
# - Rollback support
# - Template rendering with dry-run
#
# Author: shipctl
# License: MIT
#==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/colors.sh"
source "${SCRIPT_DIR}/history.sh"

# Helm configuration
HELM_REPO_CACHE="${HOME}/.shipctl/helm/cache"
HELM_VALUES_DIR="${HOME}/.shipctl/helm/values"

#------------------------------------------------------------------------------
# Initialize helm directories
#------------------------------------------------------------------------------
helm_init() {
    mkdir -p "$HELM_REPO_CACHE" "$HELM_VALUES_DIR"
}

#------------------------------------------------------------------------------
# Update Helm repositories
#------------------------------------------------------------------------------
helm_repo_update() {
    echo -e "${BOLD}Updating Helm repositories...${RESET}"

    if helm repo update 2>/dev/null; then
        log_success "Helm repositories updated"
    else
        log_warn "Failed to update repositories (may need 'helm repo add' first)"
    fi
}

#------------------------------------------------------------------------------
# Deploy using Helm chart
#------------------------------------------------------------------------------
helm_deploy() {
    local service="$1"
    local chart="$2"
    local release_name="${3:-}"
    local namespace="${4:-default}"
    local values_file="${5:-}"
    local set_values="${6:-}"
    local dry_run="${7:-false}"

    helm_init

    # Default release name to service
    [[ -z "$release_name" ]] && release_name="$service"

    echo ""
    echo -e "${BOLD}━━━ Helm Deploy: ${service} ━━━${RESET}"
    echo -e "  Chart: ${chart}"
    echo -e "  Release: ${release_name}"
    echo -e "  Namespace: ${namespace}"

    # Check if chart exists locally or remotely
    local chart_path="$chart"
    if [[ ! -d "$chart_path" && ! -f "$chart_path" ]]; then
        # Try as remote chart
        if ! helm search repo "$chart" --output json 2>/dev/null | grep -q .; then
            log_error "Chart not found: $chart"
            return 1
        fi
        chart_path="oci://$chart"
    fi

    # Build helm upgrade command
    local cmd="helm upgrade --install"
    cmd+=" --namespace '$namespace'"
    cmd+=" --create-namespace"
    cmd+=" --timeout 5m"
    cmd+=" --wait"

    if [[ "$dry_run" == "true" ]]; then
        cmd+=" --dry-run --debug"
        echo -e "${MAGENTA}  ⚡ DRY-RUN${RESET}"
    fi

    # Add values file
    if [[ -n "$values_file" && -f "$values_file" ]]; then
        cmd+=" --values '$values_file'"
        echo -e "  Values: ${values_file}"
    fi

    # Add set values
    if [[ -n "$set_values" ]]; then
        IFS=',' read -ra sets <<< "$set_values"
        for s in "${sets[@]}"; do
            cmd+=" --set '$s'"
        done
    fi

    cmd+=" '$release_name'"
    cmd+=" '$chart_path'"

    echo ""
    echo -e "${GRAY}  Executing: helm upgrade --install ...${RESET}"

    # Execute
    local start_time
    start_time=$(date +%s)
    local result=0

    if eval "$cmd" 2>&1; then
        local end_time
        end_time=$(date +%s)
        local duration=$((end_time - start_time))

        echo -e "${GREEN}  ✓ Deployed${RESET} (${duration}s)"

        # Record to history
        local image_tag
        image_tag=$(helm list -n "$namespace" -o json 2>/dev/null | grep -o '"version":"[^"]*"' | head -1 | cut -d'"' -f4 || echo "v1")
        history_record "$service" "success" "$namespace" "${chart}:${image_tag:-latest}" "$duration"

        return 0
    else
        local end_time
        end_time=$(date +%s)
        local duration=$((end_time - start_time))

        echo -e "${RED}  ✗ Failed${RESET}"
        history_record "$service" "failure" "$namespace" "$chart" "$duration"

        return 1
    fi
}

#------------------------------------------------------------------------------
# Rollback Helm release
#------------------------------------------------------------------------------
helm_rollback() {
    local release_name="$1"
    local namespace="${2:-default}"
    local revision="${3:-1}"
    local dry_run="${4:-false}"

    echo ""
    echo -e "${BOLD}━━━ Helm Rollback: ${release_name} ━━━${RESET}"
    echo -e "  Namespace: ${namespace}"
    echo -e "  Revision: ${revision}"

    local cmd="helm rollback"
    cmd+=" --namespace '$namespace'"

    if [[ "$dry_run" == "true" ]]; then
        cmd+=" --dry-run"
        echo -e "${MAGENTA}  ⚡ DRY-RUN${RESET}"
    fi

    cmd+=" '$release_name'"
    cmd+=" $revision"

    echo ""
    if eval "$cmd" 2>&1; then
        echo -e "${GREEN}  ✓ Rolled back to r${revision}${RESET}"
        return 0
    else
        echo -e "${RED}  ✗ Rollback failed${RESET}"
        return 1
    fi
}

#------------------------------------------------------------------------------
# List Helm releases
#------------------------------------------------------------------------------
helm_list() {
    local namespace="${1:-}"
    local format="${2:-table}"  # table, json, yaml

    local cmd="helm list"
    [[ -n "$namespace" ]] && cmd+=" --namespace '$namespace'"
    cmd+=" --output $format"

    eval "$cmd" 2>/dev/null
}

#------------------------------------------------------------------------------
# Show Helm values
#------------------------------------------------------------------------------
helm_show_values() {
    local release_name="$1"
    local namespace="${2:-default}"

    helm show values "$release_name" --namespace "$namespace" 2>/dev/null || {
        log_error "Release not found: $release_name"
        return 1
    }
}

#------------------------------------------------------------------------------
# Template rendering
#------------------------------------------------------------------------------
helm_template() {
    local release_name="$1"
    local chart="$2"
    local namespace="${3:-default}"
    local values_file="${4:-}"
    local set_values="${5:-}"

    local cmd="helm template"
    cmd+=" --namespace '$namespace'"

    if [[ -n "$values_file" && -f "$values_file" ]]; then
        cmd+=" --values '$values_file'"
    fi

    if [[ -n "$set_values" ]]; then
        IFS=',' read -ra sets <<< "$set_values"
        for s in "${sets[@]}"; do
            cmd+=" --set '$s'"
        done
    fi

    cmd+=" '$release_name'"
    cmd+=" '$chart'"

    eval "$cmd" 2>/dev/null
}

#------------------------------------------------------------------------------
# Save values to file
#------------------------------------------------------------------------------
helm_save_values() {
    local release_name="$1"
    local namespace="${2:-default}"
    local output_file="${3:-}"

    [[ -z "$output_file" ]] && output_file="${HELM_VALUES_DIR}/${release_name}.yaml"

    mkdir -p "$(dirname "$output_file")"

    if helm values "$release_name" --namespace "$namespace" > "$output_file" 2>/dev/null; then
        log_success "Values saved to: $output_file"
    else
        log_error "Failed to save values"
        return 1
    fi
}

#------------------------------------------------------------------------------
# Check if helm is installed
#------------------------------------------------------------------------------
helm_check() {
    if command -v helm &>/dev/null; then
        local version
        version=$(helm version --short 2>/dev/null || echo "unknown")
        echo -e "${GREEN}✓${RESET} Helm: $version"
        return 0
    else
        echo -e "${RED}✗${RESET} Helm: not installed"
        echo -e "${GRAY}  Install: https://helm.sh/docs/intro/install/${RESET}"
        return 1
    fi
}
