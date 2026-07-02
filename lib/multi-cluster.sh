#!/usr/bin/env bash
#==============================================================================
# MULTI-CLUSTER.SH - Multi-Cluster Kubernetes Management
#
# Manage multiple Kubernetes clusters:
# - Add/remove clusters
# - Switch context
# - Deploy to multiple clusters
# - Cluster health overview
#
# Author: shipctl
# License: MIT
#==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/colors.sh"

# Cluster config directory
CLUSTER_CONFIG_DIR="${HOME}/.shipctl/clusters"
CLUSTER_CURRENT_FILE="${CLUSTER_CONFIG_DIR}/current"

#------------------------------------------------------------------------------
# Initialize cluster config
#------------------------------------------------------------------------------
clusters_init() {
    mkdir -p "$CLUSTER_CONFIG_DIR"
}

#------------------------------------------------------------------------------
# Add a cluster
#------------------------------------------------------------------------------
clusters_add() {
    local name="$1"
    local kubeconfig="${2:-}"
    local context="${3:-}"

    clusters_init

    if [[ -z "$name" ]]; then
        echo ""
        echo -e "${BOLD}Add Cluster${RESET}"
        echo ""
        read -p "Cluster name: " name
        read -p "Kubeconfig path (or press Enter for ~/.kube/config): " kubeconfig
        [[ -z "$kubeconfig" ]] && kubeconfig="${HOME}/.kube/config"
        read -p "Context name (or press Enter to auto-detect): " context
    fi

    [[ -z "$name" ]] && {
        log_error "Cluster name is required"
        return 1
    }

    local cluster_file="${CLUSTER_CONFIG_DIR}/${name}.conf"

    cat > "$cluster_file" <<EOF
# Cluster: ${name}
# Added: $(date)
KUBECONFIG="${kubeconfig}"
CONTEXT="${context:-${name}}"
EOF

    log_success "Cluster '$name' added"
    echo -e "  Kubeconfig: ${kubeconfig}"
    echo -e "  Context: ${context:-${name}}"
}

#------------------------------------------------------------------------------
# Remove a cluster
#------------------------------------------------------------------------------
clusters_remove() {
    local name="$1"

    if [[ -z "$name" ]]; then
        log_error "Usage: clusters_remove <name>"
        return 1
    fi

    local cluster_file="${CLUSTER_CONFIG_DIR}/${name}.conf"

    if [[ ! -f "$cluster_file" ]]; then
        log_error "Cluster '$name' not found"
        return 1
    fi

    rm "$cluster_file"

    # Clear current if it was this cluster
    if [[ -f "$CLUSTER_CURRENT_FILE" ]]; then
        local current
        current=$(cat "$CLUSTER_CURRENT_FILE")
        [[ "$current" == "$name" ]] && rm "$CLUSTER_CURRENT_FILE"
    fi

    log_success "Cluster '$name' removed"
}

#------------------------------------------------------------------------------
# List clusters
#------------------------------------------------------------------------------
clusters_list() {
    clusters_init

    echo ""
    echo -e "${BOLD}${CYAN}━━━ Clusters ━━━${RESET}"
    echo ""

    local current
    [[ -f "$CLUSTER_CURRENT_FILE" ]] && current=$(cat "$CLUSTER_CURRENT_FILE")

    local found=false
    for conf in "$CLUSTER_CONFIG_DIR"/*.conf; do
        [[ -f "$conf" ]] || continue
        found=true

        local name="${conf##*/}"
        name="${name%.conf}"

        source "$conf"

        local marker=""
        [[ "$name" == "$current" ]] && marker=" ${GREEN}(current)${RESET}"

        echo -e "  ${CYAN}${name}${RESET}${marker}"
        echo -e "    Kubeconfig: ${GRAY}${KUBECONFIG}${RESET}"
        echo -e "    Context: ${GRAY}${CONTEXT}${RESET}"
        echo ""
    done

    if [[ "$found" == "false" ]]; then
        echo -e "${GRAY}No clusters configured${RESET}"
        echo ""
        echo -e "Add a cluster:"
        echo -e "  ${CYAN}shipctl cluster add my-cluster ~/.kube/config${RESET}"
        echo ""
    fi
}

#------------------------------------------------------------------------------
# Switch to a cluster
#------------------------------------------------------------------------------
clusters_switch() {
    local name="$1"

    if [[ -z "$name" ]]; then
        log_error "Usage: clusters_switch <name>"
        return 1
    fi

    local cluster_file="${CLUSTER_CONFIG_DIR}/${name}.conf"

    if [[ ! -f "$cluster_file" ]]; then
        log_error "Cluster '$name' not found"
        echo ""
        clusters_list
        return 1
    fi

    source "$cluster_file"

    # Verify cluster is accessible
    if command -v kubectl &>/dev/null; then
        if ! KUBECONFIG="$KUBECONFIG" kubectl cluster-info --context "$CONTEXT" &>/dev/null; then
            log_warn "Cluster '$name' may not be accessible"
            log_info "Verify kubeconfig: $KUBECONFIG"
            log_info "Verify context: $CONTEXT"
        fi
    fi

    clusters_init
    echo "$name" > "$CLUSTER_CURRENT_FILE"

    log_success "Switched to cluster: $name"
}

#------------------------------------------------------------------------------
# Get current cluster
#------------------------------------------------------------------------------
clusters_current() {
    if [[ -f "$CLUSTER_CURRENT_FILE" ]]; then
        cat "$CLUSTER_CURRENT_FILE"
    fi
}

#------------------------------------------------------------------------------
# Get cluster config for kubectl/helm
#------------------------------------------------------------------------------
clusters_get_config() {
    local name="${1:-$(clusters_current)}"

    if [[ -z "$name" ]]; then
        # Return default
        echo ""
        return
    fi

    local cluster_file="${CLUSTER_CONFIG_DIR}/${name}.conf"

    if [[ -f "$cluster_file" ]]; then
        source "$cluster_file"
        echo "KUBECONFIG=$KUBECONFIG"
        echo "CONTEXT=$CONTEXT"
    fi
}

#------------------------------------------------------------------------------
# Deploy to multiple clusters
#------------------------------------------------------------------------------
clusters_deploy() {
    local service="$1"
    shift
    local clusters=("$@")

    if [[ ${#clusters[@]} -eq 0 ]]; then
        # Deploy to all clusters
        clusters=()
        for conf in "$CLUSTER_CONFIG_DIR"/*.conf; do
            [[ -f "$conf" ]] || continue
            local name="${conf##*/}"
            name="${name%.conf}"
            clusters+=("$name")
        done
    fi

    if [[ ${#clusters[@]} -eq 0 ]]; then
        log_error "No clusters to deploy to"
        return 1
    fi

    echo ""
    echo -e "${BOLD}${CYAN}━━━ Multi-Cluster Deploy: ${service} ━━━${RESET}"
    echo -e "  Clusters: ${clusters[*]}"
    echo ""

    local failed=0

    for cluster in "${clusters[@]}"; do
        echo -e "${BOLD}━━━ Cluster: ${cluster} ━━━${RESET}"

        local cluster_file="${CLUSTER_CONFIG_DIR}/${cluster}.conf"
        if [[ ! -f "$cluster_file" ]]; then
            echo -e "${RED}  ✗ Cluster not found${RESET}"
            ((failed++)) || true
            continue
        fi

        source "$cluster_file"

        # Deploy with this cluster's config
        KUBECONFIG="$KUBECONFIG" kubectl --context "$CONTEXT" apply -f - <<< "$service" 2>&1 || {
            echo -e "${RED}  ✗ Deploy failed${RESET}"
            ((failed++)) || true
        }

        echo ""
    done

    if ((failed > 0)); then
        echo -e "${RED}${failed} cluster(s) failed${RESET}"
        return 1
    else
        echo -e "${GREEN}All clusters deployed successfully!${RESET}"
        return 0
    fi
}

#------------------------------------------------------------------------------
# Show cluster status/health
#------------------------------------------------------------------------------
clusters_status() {
    local name="${1:-}"

    echo ""
    echo -e "${BOLD}${CYAN}━━━ Cluster Status ━━━${RESET}"
    echo ""

    local clusters=()
    if [[ -n "$name" ]]; then
        clusters=("$name")
    else
        for conf in "$CLUSTER_CONFIG_DIR"/*.conf; do
            [[ -f "$conf" ]] || continue
            local n="${conf##*/}"
            clusters+=("${n%.conf}")
        done
    fi

    for cluster in "${clusters[@]}"; do
        local cluster_file="${CLUSTER_CONFIG_DIR}/${cluster}.conf"

        if [[ ! -f "$cluster_file" ]]; then
            continue
        fi

        source "$cluster_file"

        echo -e "${BOLD}${CYAN}${cluster}${RESET}"

        if command -v kubectl &>/dev/null; then
            # Get cluster info
            local info
            info=$(KUBECONFIG="$KUBECONFIG" kubectl --context "$CONTEXT" cluster-info 2>&1) || true

            if echo "$info" | grep -q "Running"; then
                echo -e "  ${GREEN}✓${RESET} Status: Running"

                # Get node count
                local nodes
                nodes=$(KUBECONFIG="$KUBECONFIG" kubectl --context "$CONTEXT" get nodes --no-headers 2>/dev/null | wc -l)
                echo -e "  Nodes: $nodes"

                # Get pod count
                local pods
                pods=$(KUBECONFIG="$KUBECONFIG" kubectl --context "$CONTEXT" get pods --all-namespaces --no-headers 2>/dev/null | wc -l)
                echo -e "  Pods: $pods"
            else
                echo -e "  ${RED}✗${RESET} Status: Unreachable"
            fi
        else
            echo -e "  ${GRAY}kubectl not installed${RESET}"
        fi

        echo ""
    done
}

#------------------------------------------------------------------------------
# Export kubeconfig for a cluster
#------------------------------------------------------------------------------
clusters_export() {
    local name="$1"

    if [[ -z "$name" ]]; then
        log_error "Usage: clusters_export <name>"
        return 1
    fi

    local cluster_file="${CLUSTER_CONFIG_DIR}/${name}.conf"

    if [[ ! -f "$cluster_file" ]]; then
        log_error "Cluster '$name' not found"
        return 1
    fi

    source "$cluster_file"

    echo "export KUBECONFIG=$KUBECONFIG"
    echo "export CONTEXT=$CONTEXT"
}
