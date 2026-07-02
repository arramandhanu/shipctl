#!/usr/bin/env bash
#==============================================================================
# CHECKS.SH - Pre-flight check functions
#==============================================================================

# Source dependencies
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/colors.sh"

#------------------------------------------------------------------------------
# Check: Git working directory is clean
#------------------------------------------------------------------------------
check_git_clean() {
    local target_dir="${1:-.}"
    
    if ! git -C "$target_dir" diff --quiet HEAD 2>/dev/null; then
        log_warn "Git working directory has uncommitted changes"
        return 1
    fi
    
    if [[ -n "$(git -C "$target_dir" status --porcelain 2>/dev/null)" ]]; then
        log_warn "Git working directory has untracked files"
        return 1
    fi
    
    log_success "Git working directory is clean"
    return 0
}

#------------------------------------------------------------------------------
# Check: Docker daemon is running
#------------------------------------------------------------------------------
check_docker_running() {
    if ! docker info &>/dev/null; then
        log_error "Docker daemon is not running"
        return 1
    fi
    
    log_success "Docker daemon is running"
    return 0
}

#------------------------------------------------------------------------------
# Check: DockerHub credentials are valid
#------------------------------------------------------------------------------
check_docker_login() {
    local username="${DOCKERHUB_USERNAME:-}"
    local password="${DOCKERHUB_PASSWORD:-}"
    local temp_pw_file=""

    if [[ -z "$username" || -z "$password" ]]; then
        log_error "DOCKERHUB_USERNAME or DOCKERHUB_PASSWORD not set"
        return 1
    fi

    # SEC-01: Use temp file to avoid password exposure in /proc
    temp_pw_file=$(mktemp) && chmod 600 "$temp_pw_file"
    echo -n "$password" > "$temp_pw_file"

    if docker login -u "$username" --password-stdin < "$temp_pw_file" &>/dev/null; then
        log_success "DockerHub credentials validated"
        rm -f "$temp_pw_file"
        return 0
    else
        log_error "DockerHub login failed"
        rm -f "$temp_pw_file"
        return 1
    fi
}

#------------------------------------------------------------------------------
# Check: SSH key exists and is readable
#------------------------------------------------------------------------------
check_ssh_key() {
    local ssh_key="${1:-${SSH_KEY:-${HOME}/.ssh/id_rsa}}"
    
    # Expand ~ if present
    ssh_key="${ssh_key/#\~/$HOME}"
    
    if [[ ! -f "$ssh_key" ]]; then
        log_error "SSH key not found: $ssh_key"
        return 1
    fi
    
    if [[ ! -r "$ssh_key" ]]; then
        log_error "SSH key not readable: $ssh_key"
        return 1
    fi
    
    log_success "SSH key found: $ssh_key"
    return 0
}

#------------------------------------------------------------------------------
# Check: SSH connection to remote server
#------------------------------------------------------------------------------
check_ssh_connection() {
    local remote_host="${1:-${REMOTE_HOST:-}}"
    local remote_user="${2:-${REMOTE_USER:-}}"
    local ssh_key="${3:-${SSH_KEY:-${HOME}/.ssh/id_rsa}}"
    local timeout="${4:-10}"
    
    # Expand ~ if present
    ssh_key="${ssh_key/#\~/$HOME}"
    
    if [[ -z "$remote_host" || -z "$remote_user" ]]; then
        log_error "REMOTE_HOST or REMOTE_USER not set"
        return 1
    fi
    
    if ssh -i "$ssh_key" -o ConnectTimeout="$timeout" -o BatchMode=yes \
           "${remote_user}@${remote_host}" "exit 0" 2>/dev/null; then
        log_success "Remote server is reachable: $remote_host"
        return 0
    else
        log_error "Cannot connect to remote server: $remote_host"
        return 1
    fi
}

#------------------------------------------------------------------------------
# Check: Required environment variables are set
#------------------------------------------------------------------------------
check_env_vars() {
    local missing=()
    local required_vars=("$@")
    
    for var in "${required_vars[@]}"; do
        if [[ -z "${!var:-}" ]]; then
            missing+=("$var")
        fi
    done
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        log_error "Missing required environment variables: ${missing[*]}"
        return 1
    fi
    
    log_success "Required environment variables are set"
    return 0
}

#------------------------------------------------------------------------------
# Check: Dockerfile exists in target directory
#------------------------------------------------------------------------------
check_dockerfile() {
    local target_dir="${1:-.}"
    local dockerfile="${target_dir}/Dockerfile"
    
    if [[ ! -f "$dockerfile" ]]; then
        log_error "Dockerfile not found in: $target_dir"
        return 1
    fi
    
    log_success "Dockerfile found in: $target_dir"
    return 0
}

#------------------------------------------------------------------------------
# Check: Required commands exist
#------------------------------------------------------------------------------
check_commands() {
    local missing=()
    local required_cmds=("$@")
    
    for cmd in "${required_cmds[@]}"; do
        if ! command -v "$cmd" &>/dev/null; then
            missing+=("$cmd")
        fi
    done
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        log_error "Missing required commands: ${missing[*]}"
        return 1
    fi
    
    log_success "Required commands are available"
    return 0
}

#------------------------------------------------------------------------------
# Check: Remote docker-compose file exists
#------------------------------------------------------------------------------
check_remote_compose() {
    local remote_host="${1:-${REMOTE_HOST:-}}"
    local remote_user="${2:-${REMOTE_USER:-}}"
    local remote_compose_dir="${3:-${REMOTE_COMPOSE_DIR:-}}"
    local ssh_key="${4:-${SSH_KEY:-${HOME}/.ssh/id_rsa}}"
    
    # Expand ~ if present
    ssh_key="${ssh_key/#\~/$HOME}"
    
    if ssh -i "$ssh_key" -o BatchMode=yes "${remote_user}@${remote_host}" \
           "test -f '${remote_compose_dir}/docker-compose.yaml' || test -f '${remote_compose_dir}/docker-compose.yml'" 2>/dev/null; then
        log_success "Remote docker-compose file exists"
        return 0
    else
        log_error "Remote docker-compose file not found in: $remote_compose_dir"
        return 1
    fi
}

#------------------------------------------------------------------------------
# Check: Disk space on remote server
#------------------------------------------------------------------------------
check_remote_disk_space() {
    local remote_host="${1:-${REMOTE_HOST:-}}"
    local remote_user="${2:-${REMOTE_USER:-}}"
    local ssh_key="${3:-${SSH_KEY:-${HOME}/.ssh/id_rsa}}"
    local min_space_mb="${4:-1024}"  # Default 1GB minimum
    
    # Expand ~ if present
    ssh_key="${ssh_key/#\~/$HOME}"
    
    local available_kb
    available_kb=$(ssh -i "$ssh_key" -o BatchMode=yes "${remote_user}@${remote_host}" \
                   "df -k / | tail -1 | awk '{print \$4}'" 2>/dev/null)
    
    if [[ -z "$available_kb" ]]; then
        log_warn "Could not check remote disk space"
        return 0
    fi
    
    local available_mb=$((available_kb / 1024))
    
    if ((available_mb < min_space_mb)); then
        log_warn "Low disk space on remote: ${available_mb}MB available (min: ${min_space_mb}MB)"
        return 1
    fi
    
    log_success "Remote disk space OK: ${available_mb}MB available"
    return 0
}

#------------------------------------------------------------------------------
# Run all pre-flight checks
#------------------------------------------------------------------------------
run_preflight_checks() {
    local service_dir="${1:-.}"
    local skip_git="${2:-false}"
    local git_url="${3:-}"
    local orchestrator="${4:-${ORCHESTRATOR:-compose}}"
    local provider="${5:-${CLOUD_PROVIDER:-local}}"
    local skip_build="${6:-false}"
    local failed=0
    local is_cloud="false"

    if declare -F provider_is_cloud >/dev/null 2>&1; then
        if provider_is_cloud "$provider"; then
            is_cloud="true"
        fi
    elif [[ "$provider" != "local" ]]; then
        is_cloud="true"
    fi
    
    print_section "PRE-FLIGHT CHECKS"
    
    # Build prerequisites
    if [[ "$skip_build" != "true" ]]; then
        check_commands docker || ((failed++))
        check_docker_running || ((failed++))
        if [[ "$is_cloud" != "true" ]]; then
            check_docker_login || ((failed++))
        fi
    fi

    # Git is needed for git sources and clean-working-tree checks.
    if [[ -n "$git_url" || "$skip_git" != "true" ]]; then
        check_commands git || ((failed++))
    fi
    
    # Git (optional - check working directory clean)
    if [[ "$skip_git" != "true" ]]; then
        check_git_clean "$service_dir" || true  # Warning only
    fi
    
    # Git URL validation (if using Git source)
    if [[ -n "$git_url" ]]; then
        check_git_url "$git_url" || ((failed++))
    fi
    
    if [[ "$is_cloud" == "true" ]]; then
        if declare -F provider_validate >/dev/null 2>&1; then
            provider_validate "$provider" || ((failed++))
        else
            log_error "Provider validation is unavailable"
            ((failed++))
        fi
    # Kubernetes deploys use the local kubectl context rather than SSH.
    elif [[ "$orchestrator" == "kubernetes" || "$orchestrator" == "k8s" ]]; then
        orchestrator_validate "$orchestrator" || ((failed++))
    elif [[ "${LOCAL_MODE:-false}" == "true" ]]; then
        if declare -F orchestrator_validate >/dev/null 2>&1; then
            orchestrator_validate "$orchestrator" || ((failed++))
        fi
    elif [[ "${LOCAL_MODE:-false}" != "true" ]]; then
        check_commands ssh || ((failed++))
        check_ssh_key || ((failed++))
        check_ssh_connection || ((failed++))
        check_remote_compose || ((failed++))
        check_remote_disk_space || true  # Warning only
    fi
    
    # Dockerfile check (only for folder mode, Git mode checks during prepare)
    if [[ -z "$git_url" && "$skip_build" != "true" ]]; then
        check_dockerfile "$service_dir" || ((failed++))
    fi
    
    echo ""
    
    if ((failed > 0)); then
        log_error "Pre-flight checks failed: $failed error(s)"
        return 1
    fi
    
    log_success "All pre-flight checks passed"
    return 0
}

#------------------------------------------------------------------------------
# Doctor: Comprehensive environment diagnosis
#------------------------------------------------------------------------------
run_doctor() {
    local failed=0
    local warnings=0

    print_header "shipctl DOCTOR"
    echo ""
    echo -e "${BOLD}Running comprehensive environment checks...${RESET}"
    echo ""

    # Check 1: Required commands
    echo -e "${CYAN}[1/7] Checking required commands...${RESET}"
    local required_cmds=(docker git)
    for cmd in "${required_cmds[@]}"; do
        if command -v "$cmd" &>/dev/null; then
            local version
            version=$("$cmd" --version 2>/dev/null | head -1 || echo "unknown")
            echo -e "  ${GREEN}✓${RESET} $cmd: $version"
        else
            echo -e "  ${RED}✗${RESET} $cmd: not found"
            ((failed++))
        fi
    done
    echo ""

    # Check 2: Docker daemon
    echo -e "${CYAN}[2/7] Checking Docker daemon...${RESET}"
    if docker info &>/dev/null; then
        local docker_version
        docker_version=$(docker version --format '{{.Server.Version}}' 2>/dev/null || echo "unknown")
        echo -e "  ${GREEN}✓${RESET} Docker daemon running (v${docker_version})"
    else
        echo -e "  ${RED}✗${RESET} Docker daemon not running"
        ((failed++))
    fi
    echo ""

    # Check 3: Credentials
    echo -e "${CYAN}[3/7] Checking credentials...${RESET}"
    if [[ -n "${DOCKERHUB_USERNAME:-}" && -n "${DOCKERHUB_PASSWORD:-}" ]]; then
        echo -e "  ${GREEN}✓${RESET} DockerHub credentials configured"
    else
        echo -e "  ${YELLOW}⚠${RESET} DockerHub credentials not configured (DOCKERHUB_USERNAME/DOCKERHUB_PASSWORD)"
        ((warnings++))
    fi
    echo ""

    # Check 4: SSH configuration
    echo -e "${CYAN}[4/7] Checking SSH configuration...${RESET}"
    local ssh_key="${SSH_KEY:-${HOME}/.ssh/id_rsa}"
    ssh_key="${ssh_key/#\~/$HOME}"
    if [[ -f "$ssh_key" ]]; then
        echo -e "  ${GREEN}✓${RESET} SSH key found: $ssh_key"
    else
        echo -e "  ${YELLOW}⚠${RESET} SSH key not found: $ssh_key"
        ((warnings++))
    fi

    if [[ -n "${REMOTE_HOST:-}" ]]; then
        echo -e "  ${GREEN}✓${RESET} Remote host configured: $REMOTE_HOST"
    else
        echo -e "  ${YELLOW}⚠${RESET} Remote host not configured (REMOTE_HOST)"
        ((warnings++))
    fi
    echo ""

    # Check 5: Configuration files
    echo -e "${CYAN}[5/7] Checking configuration files...${RESET}"
    local config_locations=(
        "./deploy.env"
        "${HOME}/.config/shipctl/services.env"
        "/etc/shipctl/services.env"
    )
    local config_found=false
    for config in "${config_locations[@]}"; do
        if [[ -f "$config" ]]; then
            echo -e "  ${GREEN}✓${RESET} Config found: $config"
            config_found=true
        fi
    done
    if [[ "$config_found" != "true" ]]; then
        echo -e "  ${RED}✗${RESET} No configuration file found"
        ((failed++))
    fi
    echo ""

    # Check 6: Network connectivity
    echo -e "${CYAN}[6/7] Checking network connectivity...${RESET}"
    if curl -sf --connect-timeout 5 https://registry.hub.docker.com/_ping &>/dev/null; then
        echo -e "  ${GREEN}✓${RESET} Docker Hub reachable"
    else
        echo -e "  ${YELLOW}⚠${RESET} Cannot reach Docker Hub (check internet connection)"
        ((warnings++))
    fi
    echo ""

    # Check 7: Disk space
    echo -e "${CYAN}[7/7] Checking disk space...${RESET}"
    local available_kb
    available_kb=$(df -k / | tail -1 | awk '{print $4}')
    local available_gb=$((available_kb / 1024 / 1024))
    if ((available_gb >= 1)); then
        echo -e "  ${GREEN}✓${RESET} Disk space OK: ${available_gb}GB available"
    else
        echo -e "  ${YELLOW}⚠${RESET} Low disk space: ${available_gb}GB available"
        ((warnings++))
    fi
    echo ""

    # Summary
    print_divider
    echo ""
    if ((failed > 0)); then
        echo -e "${RED}${BOLD}Doctor check FAILED${RESET} - $failed error(s), $warnings warning(s)"
        echo -e "${YELLOW}Please fix the issues above before deploying.${RESET}"
        return 1
    elif ((warnings > 0)); then
        echo -e "${YELLOW}${BOLD}Doctor check PASSED with warnings${RESET} - $warnings warning(s)"
        echo -e "${YELLOW}You can deploy, but some features may not work.${RESET}"
        return 0
    else
        echo -e "${GREEN}${BOLD}Doctor check PASSED${RESET} - Everything looks good!"
        return 0
    fi
}
