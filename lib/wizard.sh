#!/usr/bin/env bash
#==============================================================================
# WIZARD.SH - Interactive Setup Wizard
#
# Guides users through initial shipctl configuration with sensible defaults.
# Creates shipctl.yaml with minimal required input.
#
#==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/colors.sh"
source "${SCRIPT_DIR}/config.sh"

#------------------------------------------------------------------------------
# Prompt functions with defaults
#------------------------------------------------------------------------------
prompt() {
    local var_name="$1"
    local prompt_text="$2"
    local default="${3:-}"
    local result=""

    if [[ -n "$default" ]]; then
        read -p "$(echo -e "${CYAN}${prompt_text}${RESET} [${default}]: ")" result
        echo "${result:-$default}"
    else
        read -p "$(echo -e "${CYAN}${prompt_text}${RESET}: ")" result
        echo "$result"
    fi
}

prompt_password() {
    local prompt_text="$1"
    local result=""

    read -s -p "$(echo -e "${CYAN}${prompt_text}: ${RESET}")" result
    echo ""
    echo "$result"
}

prompt_yesno() {
    local prompt_text="$1"
    local default="${2:-yes}"
    local result=""

    local default_text="[Y/n]"
    [[ "$default" == "no" ]] && default_text="[y/N]"

    read -p "$(echo -e "${CYAN}${prompt_text} ${default_text}${RESET}: ")" result

    case "${result:-$default}" in
        [yY]|[yY][eE][sS]) echo "yes" ;;
        [nN]|[nN][oO]) echo "no" ;;
        *) echo "$default" ;;
    esac
}

prompt_select() {
    local prompt_text="$1"
    shift
    local options=("$@")
    local selected=0

    echo ""
    echo -e "${BOLD}${prompt_text}${RESET}"
    echo ""

    local i=1
    for option in "${options[@]}"; do
        if [[ $i -eq $selected ]]; then
            echo -e "  ${GREEN}▸ ${option}${RESET}"
        else
            echo -e "  ${GRAY}  ${option}${RESET}"
        fi
        ((i++)) || true
    done

    echo ""
    echo -e "${GRAY}Use ↑↓ arrows, Enter to select${RESET}"

    # Simple key detection
    while true; do
        read -rsn1 key
        case "$key" in
            $'\e')
                read -rsn1 key
                if [[ "$key" == "[" ]]; then
                    read -rsn1 key
                    case "$key" in
                        'A') ((selected--)) || true ;;
                        'B') ((selected++)) || true ;;
                    esac
                fi
                ;;
            '')
                break
                ;;
        esac

        # Bounds check
        if ((selected < 0)); then selected=$((${#options[@]} - 1)); fi
        if ((selected >= ${#options[@]})); then selected=0; fi

        # Reprint
        echo ""
        i=0
        for option in "${options[@]}"; do
            if [[ $i -eq $selected ]]; then
                echo -e "  ${GREEN}▸ ${option}${RESET}"
            else
                echo -e "  ${GRAY}  ${option}${RESET}"
            fi
            ((i++)) || true
        done
        echo ""
        echo -e "${GRAY}Use ↑↓ arrows, Enter to select${RESET}"
    done

    echo "${options[$selected]}"
}

#------------------------------------------------------------------------------
# Auto-detect existing setup
#------------------------------------------------------------------------------
detect_existing() {
    echo -e "${GRAY}Detecting existing configuration...${RESET}"
    echo ""

    # Check for docker-compose
    if [[ -f "docker-compose.yml" ]]; then
        echo -e "  ${GREEN}✓${RESET} docker-compose.yml found"
        local services
        services=$(grep -E "^  [a-zA-Z]" docker-compose.yml 2>/dev/null | sed 's/:$//' | grep -v "^\s*#" | head -5)
        local count
        count=$(echo "$services" | wc -l | xargs)
        echo -e "  ${GRAY}  ${count} services detected${RESET}"
    elif [[ -f "docker-compose.yaml" ]]; then
        echo -e "  ${GREEN}✓${RESET} docker-compose.yaml found"
    else
        echo -e "  ${YELLOW}⚠${RESET} No docker-compose file found"
    fi

    # Check for existing config
    for file in shipctl.yaml shipctl.yml .shipctl.yaml; do
        if [[ -f "$file" ]]; then
            echo -e "  ${GREEN}✓${RESET} $file exists (will overwrite)"
        fi
    done

    # Check for .env
    if [[ -f ".env" ]]; then
        echo -e "  ${GRAY}  .env file found (credentials)${RESET}"
    fi

    echo ""
}

#------------------------------------------------------------------------------
# Wizard steps
#------------------------------------------------------------------------------
wizard_project() {
    echo -e "\n${BOLD}━━━ Step 1: Project ━━━${RESET}"
    echo ""

    PROJECT_NAME=$(prompt "Project name" "my-project")
    [[ -z "$PROJECT_NAME" ]] && PROJECT_NAME="my-project"

    COMPOSE_DIR=$(prompt "Compose directory" ".")
}

wizard_deploy_method() {
    echo -e "\n${BOLD}━━━ Step 2: Deployment Target ━━━${RESET}"
    echo ""

    DEPLOY_METHOD=$(prompt_select "How do you want to deploy?" \
        "Local (run on this machine)" \
        "Remote (via SSH)" \
        "Cloud (AWS/GCP/Azure)")

    case "$DEPLOY_METHOD" in
        *"Local"*)
            DEPLOY_METHOD="local"
            ;;
        *"Remote"*)
            DEPLOY_METHOD="ssh"
            ;;
        *"Cloud"*)
            DEPLOY_METHOD="cloud"
            ;;
    esac
}

wizard_ssh_config() {
    echo -e "\n${BOLD}━━━ SSH Configuration ━━━${RESET}"
    echo ""

    SSH_HOST=$(prompt "Server hostname/IP" "")
    SSH_USER=$(prompt "SSH user" "deploy")
    SSH_KEY=$(prompt "SSH key path" "~/.ssh/id_rsa")

    # Test SSH connection
    if [[ -n "$SSH_HOST" ]]; then
        echo ""
        echo -e "${GRAY}Testing SSH connection...${RESET}"

        local ssh_test
        ssh_test=$(ssh -o BatchMode=yes -o ConnectTimeout=5 \
            -i "${SSH_KEY/#\~/$HOME}" "${SSH_USER}@${SSH_HOST}" \
            "echo ok" 2>&1 || echo "failed")

        if [[ "$ssh_test" == "ok" ]]; then
            echo -e "  ${GREEN}✓${RESET} SSH connection successful"
        else
            echo -e "  ${YELLOW}⚠${RESET} SSH connection failed (check settings manually)"
        fi
    fi
}

wizard_cloud_config() {
    echo -e "\n${BOLD}━━━ Cloud Configuration ━━━${RESET}"
    echo ""

    CLOUD_PROVIDER=$(prompt_select "Select cloud provider:" \
        "AWS (ECS)" \
        "Google Cloud (Cloud Run)" \
        "Azure (Container Instances)" \
        "Alibaba Cloud (ECI)")

    case "$CLOUD_PROVIDER" in
        *"AWS"*) CLOUD_PROVIDER="aws" ;;
        *"Google"*) CLOUD_PROVIDER="gcp" ;;
        *"Azure"*) CLOUD_PROVIDER="azure" ;;
        *"Alibaba"*) CLOUD_PROVIDER="alibaba" ;;
    esac

    case "$CLOUD_PROVIDER" in
        aws)
            AWS_REGION=$(prompt "AWS region" "us-east-1")
            AWS_CLUSTER=$(prompt "ECS cluster name" "")
            ;;
        gcp)
            GCP_PROJECT=$(prompt "GCP project ID" "")
            GCP_REGION=$(prompt "GCP region" "us-central1")
            ;;
        azure)
            AZURE_SUBSCRIPTION=$(prompt "Azure subscription ID" "")
            AZURE_RESOURCE_GROUP=$(prompt "Resource group" "")
            ;;
    esac
}

wizard_registry() {
    echo -e "\n${BOLD}━━━ Container Registry ━━━${RESET}"
    echo ""

    REGISTRY_TYPE=$(prompt_select "Container registry:" \
        "Docker Hub" \
        "AWS ECR" \
        "Google GCR" \
        "Azure ACR" \
        "Other")

    case "$REGISTRY_TYPE" in
        *"Docker Hub"*)
            REGISTRY_URL="docker.io"
            ;;
        *"AWS"*)
            REGISTRY_URL="aws"
            ;;
        *"Google"*)
            REGISTRY_URL="gcr.io"
            ;;
        *"Azure"*)
            REGISTRY_URL="azurecr.io"
            ;;
        *"Other"*)
            REGISTRY_URL=$(prompt "Registry URL" "")
            ;;
    esac

    if [[ "$REGISTRY_TYPE" == *"Docker Hub"* ]] || [[ "$REGISTRY_TYPE" == *"Other"* ]]; then
        REGISTRY_USERNAME=$(prompt "Registry username" "")
    fi
}

wizard_services() {
    echo -e "\n${BOLD}━━━ Services ━━━${RESET}"
    echo ""

    # Detect from compose
    if [[ -f "docker-compose.yml" ]]; then
        echo -e "${GRAY}Detecting services from docker-compose.yml...${RESET}"
        COMPOSE_SERVICES=$(grep -E "^  [a-zA-Z]" docker-compose.yml 2>/dev/null | sed 's/:$//' | grep -v "^\s*#" | tr '\n' ' ')

        if [[ -n "$COMPOSE_SERVICES" ]]; then
            echo -e "  ${GREEN}✓${RESET} Found: ${COMPOSE_SERVICES}"
            echo ""

            if [[ "$(prompt_yesno "Use these services?")" == "yes" ]]; then
                SERVICES="$COMPOSE_SERVICES"
            fi
        fi
    fi

    if [[ -z "$SERVICES" ]]; then
        echo "Enter service names (comma-separated):"
        read -p "$(echo -e "${CYAN}Services${RESET}: ")" SERVICES
    fi
}

wizard_review() {
    echo -e "\n${BOLD}━━━ Review Configuration ━━━${RESET}"
    echo ""

    echo -e "${BOLD}Project:${RESET} $PROJECT_NAME"
    echo -e "${BOLD}Deploy Method:${RESET} $DEPLOY_METHOD"
    echo -e "${BOLD}Compose Dir:${RESET} ${COMPOSE_DIR:-.}"

    if [[ "$DEPLOY_METHOD" == "ssh" ]]; then
        echo -e "${BOLD}SSH Host:${RESET} ${SSH_USER}@${SSH_HOST}"
    elif [[ "$DEPLOY_METHOD" == "cloud" ]]; then
        echo -e "${BOLD}Cloud Provider:${RESET} $CLOUD_PROVIDER"
    fi

    echo -e "${BOLD}Registry:${RESET} ${REGISTRY_URL:-docker.io}"
    echo -e "${BOLD}Services:${RESET} $SERVICES"

    echo ""
}

#------------------------------------------------------------------------------
# Generate shipctl.yaml
#------------------------------------------------------------------------------
generate_config() {
    local output_file="${1:-shipctl.yaml}"

    echo -e "\n${BOLD}Generating ${output_file}...${RESET}"

    cat > "$output_file" <<EOF
# shipctl.yaml - Generated by shipctl setup wizard
# $(date)

project: ${PROJECT_NAME}

deploy:
  method: ${DEPLOY_METHOD:-local}
EOF

    if [[ "$DEPLOY_METHOD" == "ssh" ]]; then
        cat >> "$output_file" <<EOF

  remote:
    host: ${SSH_HOST}
    user: ${SSH_USER}
    ssh_key: ${SSH_KEY:-~/.ssh/id_rsa}
EOF
    fi

    if [[ "$DEPLOY_METHOD" == "cloud" ]]; then
        cat >> "$output_file" <<EOF

  provider: ${CLOUD_PROVIDER}
EOF
        case "$CLOUD_PROVIDER" in
            aws)
                cat >> "$output_file" <<EOF
  cluster: ${AWS_CLUSTER}
EOF
                ;;
            gcp)
                cat >> "$output_file" <<EOF
  project: ${GCP_PROJECT}
  region: ${GCP_REGION}
EOF
                ;;
        esac
    fi

    cat >> "$output_file" <<EOF

  compose_dir: ${COMPOSE_DIR:-.}
  orchestrator: compose

registry:
  url: ${REGISTRY_URL:-docker.io}
EOF

    if [[ -n "$REGISTRY_USERNAME" ]]; then
        cat >> "$output_file" <<EOF
  username: ${REGISTRY_USERNAME}
EOF
    fi

    # Add services section
    echo "" >> "$output_file"
    echo "# Services (auto-detected from docker-compose.yml if not listed)" >> "$output_file"
    echo "# services:" >> "$output_file"

    # Add each service with defaults
    IFS=',' read -ra svc_array <<< "$SERVICES"
    for svc in "${svc_array[@]}"; do
        svc=$(echo "$svc" | xargs)
        [[ -z "$svc" ]] && continue

        cat >> "$output_file" <<EOF
#   - name: ${svc}
#     directory: ./${svc}
#     health:
#       type: http
#       port: 8080
#       path: /health
EOF
    done

    echo ""
    echo -e "${GREEN}✓${RESET} Created: $output_file"
}

#------------------------------------------------------------------------------
# Generate .env.example
#------------------------------------------------------------------------------
generate_env_example() {
    echo -e "\n${BOLD}Generating .env.example...${RESET}"

    cat > ".env.example" <<EOF
# Registry credentials (required)
DOCKER_REGISTRY_PASSWORD=your-token-or-password

# SSH (for remote deployment)
# SSH_KEY=~/.ssh/id_rsa

# Cloud credentials (as needed)
# AWS_ACCESS_KEY_ID=...
# AWS_SECRET_ACCESS_KEY=...
# GCP_PROJECT_ID=...
# GOOGLE_APPLICATION_CREDENTIALS=...
# AZURE_SUBSCRIPTION_ID=...
EOF

    echo -e "${GREEN}✓${RESET} Created: .env.example"
    echo ""
    echo -e "${YELLOW}⚠${RESET} Copy .env.example to .env and add your credentials:"
    echo "    ${CYAN}cp .env.example .env${RESET}"
}

#------------------------------------------------------------------------------
# Main wizard flow
#------------------------------------------------------------------------------
run_wizard() {
    echo ""
    echo -e "${BOLD}${CYAN}╔════════════════════════════════════════╗${RESET}"
    echo -e "${BOLD}${CYAN}║     shipctl Interactive Setup          ║${RESET}"
    echo -e "${BOLD}${CYAN}╚════════════════════════════════════════╝${RESET}"
    echo ""
    echo -e "${GRAY}This wizard will help you create a shipctl.yaml configuration.${RESET}"
    echo ""

    # Detect existing
    detect_existing

    # Run wizard steps
    wizard_project
    wizard_deploy_method

    [[ "$DEPLOY_METHOD" == "ssh" ]] && wizard_ssh_config
    [[ "$DEPLOY_METHOD" == "cloud" ]] && wizard_cloud_config

    wizard_registry
    wizard_services
    wizard_review

    # Confirm
    echo ""
    if [[ "$(prompt_yesno "Save configuration?" "yes")" != "yes" ]]; then
        echo -e "${YELLOW}Setup cancelled.${RESET}"
        return 1
    fi

    # Generate files
    generate_config
    generate_env_example

    echo ""
    echo -e "${BOLD}${GREEN}✓ Setup complete!${RESET}"
    echo ""
    echo -e "Next steps:"
    echo -e "  ${CYAN}1.${RESET} Add credentials: ${CYAN}cp .env.example .env && nano .env${RESET}"
    echo -e "  ${CYAN}2.${RESET} Test deployment: ${CYAN}shipctl --dry-run${RESET}"
    echo -e "  ${CYAN}3.${RESET} Deploy: ${CYAN}shipctl${RESET}"
    echo ""
}
