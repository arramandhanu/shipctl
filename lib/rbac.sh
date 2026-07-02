#!/usr/bin/env bash
#==============================================================================
# RBAC.SH - Role-Based Access Control
#
# Provides RBAC functionality for multi-user deployments:
# - User management
# - Role definitions
# - Permission checking
# - Audit logging
#
# Author: shipctl
# License: MIT
#==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/colors.sh"

# Default roles
readonly RBAC_ROLE_ADMIN="admin"
readonly RBAC_ROLE_DEPLOYER="deployer"
readonly RBAC_ROLE_VIEWER="viewer"

#------------------------------------------------------------------------------
# Get RBAC directory (runtime evaluation for testability)
#------------------------------------------------------------------------------
rbac_get_dir() {
    echo "${SHIPCTL_RBAC_DIR:-${HOME}/.shipctl/rbac}"
}

rbac_get_users_file() {
    echo "$(rbac_get_dir)/users.yaml"
}

rbac_get_roles_file() {
    echo "$(rbac_get_dir)/roles.yaml"
}

rbac_get_audit_file() {
    echo "$(rbac_get_dir)/audit.log"
}

#------------------------------------------------------------------------------
# Initialize RBAC directory and default roles
#------------------------------------------------------------------------------
rbac_init() {
    local RBAC_DIR
    RBAC_DIR=$(rbac_get_dir)
    local RBAC_ROLES_FILE
    RBAC_ROLES_FILE=$(rbac_get_roles_file)
    local RBAC_USERS_FILE
    RBAC_USERS_FILE=$(rbac_get_users_file)
    local RBAC_AUDIT_FILE
    RBAC_AUDIT_FILE=$(rbac_get_audit_file)

    if [[ ! -d "$RBAC_DIR" ]]; then
        mkdir -p "$RBAC_DIR"
    fi

    # Create default roles if not exists
    if [[ ! -f "$RBAC_ROLES_FILE" ]]; then
        cat > "$RBAC_ROLES_FILE" <<'EOF'
# RBAC Roles Configuration
# Define roles and their permissions

roles:
  admin:
    description: Full administrative access
    permissions:
      - deploy:all
      - rollback:all
      - config:read
      - config:write
      - users:manage
      - audit:read
      - catalog:manage
      - gitops:sync
      - gitops:admin

  deployer:
    description: Can deploy and rollback services
    permissions:
      - deploy:all
      - rollback:all
      - config:read
      - catalog:read
      - history:read
      - gitops:sync

  viewer:
    description: Read-only access
    permissions:
      - config:read
      - catalog:read
      - history:read
      - status:read
EOF
        log_info "Created default roles configuration"
    fi

    # Create empty users file if not exists
    if [[ ! -f "$RBAC_USERS_FILE" ]]; then
        cat > "$RBAC_USERS_FILE" <<'EOF'
# RBAC Users Configuration
# Define users and their roles

users: []
EOF
    fi

    # Create audit log
    if [[ ! -f "$RBAC_AUDIT_FILE" ]]; then
        touch "$RBAC_AUDIT_FILE"
    fi
}

#------------------------------------------------------------------------------
# Log audit event
#------------------------------------------------------------------------------
rbac_audit() {
    local action="$1"
    local user="${2:-unknown}"
    local resource="$3"
    local result="${4:-unknown}"
    local details="${5:-}"

    local RBAC_AUDIT_FILE
    RBAC_AUDIT_FILE=$(rbac_get_audit_file)

    echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) | $user | $action | $resource | $result | $details" >> "$RBAC_AUDIT_FILE"
}

#------------------------------------------------------------------------------
# Get current user
#------------------------------------------------------------------------------
rbac_current_user() {
    # Check environment variable first
    if [[ -n "${SHIPCTL_USER:-}" ]]; then
        echo "$SHIPCTL_USER"
        return 0
    fi

    # Check git user
    if command -v git &>/dev/null; then
        local git_user
        git_user=$(git config user.name 2>/dev/null)
        if [[ -n "$git_user" ]]; then
            echo "$git_user"
            return 0
        fi
    fi

    # Fallback to hostname
    echo "$(whoami)@$(hostname)"
}

#------------------------------------------------------------------------------
# Get user roles
#------------------------------------------------------------------------------
rbac_get_user_roles() {
    local username="$1"

    rbac_init

    local RBAC_USERS_FILE
    RBAC_USERS_FILE=$(rbac_get_users_file)

    if [[ ! -f "$RBAC_USERS_FILE" ]]; then
        return 1
    fi

    # Simple grep-based extraction (no jq dependency)
    local in_user=false
    local roles=""

    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ "$line" =~ ^[[:space:]]*${username}: ]]; then
            in_user=true
            roles="${line#*:}"
            roles="${roles# }"
        elif [[ "$in_user" == "true" && "$line" =~ ^[[:space:]]+- ]]; then
            roles+=" ${line#- }"
        elif [[ "$in_user" == "true" && "$line" =~ ^[[:space:]]*[^:] ]]; then
            in_user=false
        fi
    done < "$RBAC_USERS_FILE"

    echo "$roles"
}

#------------------------------------------------------------------------------
# Check if user has permission
#------------------------------------------------------------------------------
rbac_has_permission() {
    local username="$1"
    local permission="$2"

    rbac_init

    # Admin always has all permissions
    local user_roles
    user_roles=$(rbac_get_user_roles "$username")

    if [[ "$user_roles" =~ $RBAC_ROLE_ADMIN ]]; then
        return 0
    fi

    # Check each role
    for role in $user_roles; do
        # Get role permissions
        local role_perms
        role_perms=$(rbac_get_role_permissions "$role")

        # Check exact match
        if [[ " $role_perms " =~ " $permission " ]]; then
            return 0
        fi

        # Check wildcard match (e.g., deploy:all matches deploy:frontend)
        local perm_type="${permission%%:*}"

        # deploy:all matches any deploy
        if [[ " $role_perms " =~ " ${perm_type}:all " ]]; then
            return 0
        fi
    done

    return 1
}

#------------------------------------------------------------------------------
# Get role permissions
#------------------------------------------------------------------------------
rbac_get_role_permissions() {
    local role="$1"

    rbac_init

    local RBAC_ROLES_FILE
    RBAC_ROLES_FILE=$(rbac_get_roles_file)

    if [[ ! -f "$RBAC_ROLES_FILE" ]]; then
        return 1
    fi

    # Extract permissions for role
    local in_role=false
    local perms=""

    while IFS= read -r line || [[ -n "$line" ]]; do
        # Match role name (handle both YAML formats)
        if [[ "$line" =~ ^[[:space:]]*${role}: ]]; then
            in_role=true
        elif [[ "$in_role" == "true" && "$line" =~ ^[[:space:]]*permissions: ]]; then
            continue
        elif [[ "$in_role" == "true" && "$line" =~ ^[[:space:]]+- ]]; then
            local perm="${line#- }"
            perms+=" $perm"
        elif [[ "$in_role" == "true" && "$line" =~ ^[[:space:]]*[^:] ]]; then
            # End of role definition
            if [[ -n "$perms" ]]; then
                break
            fi
        fi
    done < "$RBAC_ROLES_FILE"

    echo "$perms"
}

#------------------------------------------------------------------------------
# Authorize action
#------------------------------------------------------------------------------
rbac_authorize() {
    local permission="$1"
    local resource="${2:-unknown}"

    local username
    username=$(rbac_current_user)

    if rbac_has_permission "$username" "$permission"; then
        rbac_audit "ALLOW" "$username" "$permission" "$resource"
        return 0
    fi

    rbac_audit "DENY" "$username" "$permission" "$resource"
    log_error "Permission denied: $permission"
    return 1
}

#------------------------------------------------------------------------------
# Add user
#------------------------------------------------------------------------------
rbac_add_user() {
    local username="$1"
    local role="${2:-$RBAC_ROLE_VIEWER}"

    rbac_init

    local RBAC_USERS_FILE
    RBAC_USERS_FILE=$(rbac_get_users_file)

    # Check if user exists
    if grep -q "^[[:space:]]*${username}:" "$RBAC_USERS_FILE" 2>/dev/null; then
        log_error "User already exists: $username"
        return 1
    fi

    # Add user
    echo "  ${username}: ${role}" >> "$RBAC_USERS_FILE"

    rbac_audit "USER_ADD" "admin" "$username" "added" "role: $role"
    log_success "User added: $username (role: $role)"
}

#------------------------------------------------------------------------------
# Remove user
#------------------------------------------------------------------------------
rbac_remove_user() {
    local username="$1"

    rbac_init

    local RBAC_USERS_FILE
    RBAC_USERS_FILE=$(rbac_get_users_file)

    if ! grep -q "^[[:space:]]*${username}:" "$RBAC_USERS_FILE" 2>/dev/null; then
        log_error "User not found: $username"
        return 1
    fi

    # Remove user (simple sed-based)
    sed -i.bak "/^[[:space:]]*${username}:/d" "$RBAC_USERS_FILE" && rm -f "$RBAC_USERS_FILE.bak"

    rbac_audit "USER_REMOVE" "admin" "$username" "removed"
    log_success "User removed: $username"
}

#------------------------------------------------------------------------------
# Update user role
#------------------------------------------------------------------------------
rbac_update_user() {
    local username="$1"
    local new_role="$2"

    rbac_init

    local RBAC_USERS_FILE
    RBAC_USERS_FILE=$(rbac_get_users_file)

    if ! grep -q "^[[:space:]]*${username}:" "$RBAC_USERS_FILE" 2>/dev/null; then
        log_error "User not found: $username"
        return 1
    fi

    # Update role
    sed -i.bak "s/^[[:space:]]*${username}:.*/  ${username}: ${new_role}/" "$RBAC_USERS_FILE" && rm -f "$RBAC_USERS_FILE.bak"

    rbac_audit "USER_UPDATE" "admin" "$username" "role_changed" "new_role: $new_role"
    log_success "User updated: $username (new role: $new_role)"
}

#------------------------------------------------------------------------------
# List users
#------------------------------------------------------------------------------
rbac_list_users() {
    rbac_init

    local RBAC_USERS_FILE
    RBAC_USERS_FILE=$(rbac_get_users_file)

    echo ""
    printf "%-25s %-15s %-20s\n" "USERNAME" "ROLE" "LAST CHECK"
    printf "%-25s %-15s %-20s\n" "────────────────────────" "───────────────" "────────────────────"

    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ "$line" =~ ^[[:space:]]*([^:]+):[[:space:]]*(.+) ]]; then
            local username="${BASH_REMATCH[1]}"
            local role="${BASH_REMATCH[2]}"
            role="${role#"${role%%[![:space:]]*}"}"

            printf "%-25s %-15s %-20s\n" "$username" "$role" "-"
        fi
    done < "$RBAC_USERS_FILE"

    echo ""
}

#------------------------------------------------------------------------------
# Show audit log
#------------------------------------------------------------------------------
rbac_show_audit() {
    local lines="${1:-50}"

    rbac_init

    local RBAC_AUDIT_FILE
    RBAC_AUDIT_FILE=$(rbac_get_audit_file)

    if [[ ! -f "$RBAC_AUDIT_FILE" ]]; then
        echo "No audit log found"
        return 0
    fi

    echo ""
    echo -e "${BOLD}━━━ Audit Log (last ${lines} entries) ━━━${RESET}"
    echo ""

    tail -n "$lines" "$RBAC_AUDIT_FILE" | while IFS= read -r line || [[ -n "$line" ]]; do
        local timestamp user action resource result
        IFS='|' read -r timestamp user action resource result <<< "$line"

        local action_colored
        case "$action" in
            ALLOW) action_colored="\033[0;32m${action}\033[0m" ;;
            DENY) action_colored="\033[0;31m${action}\033[0m" ;;
            *) action_colored="$action" ;;
        esac

        printf "%-20s %-20s %-12b %-15s %-10s\n" \
            "$timestamp" "$user" "$action_colored" "$resource" "$result"
    done

    echo ""
}

#------------------------------------------------------------------------------
# Check service deployment permission
#------------------------------------------------------------------------------
rbac_can_deploy() {
    local service="$1"

    local username
    username=$(rbac_current_user)

    # Check service-specific permission
    if rbac_has_permission "$username" "deploy:$service"; then
        return 0
    fi

    # Check global deploy permission
    if rbac_has_permission "$username" "deploy:all"; then
        return 0
    fi

    rbac_audit "DENY" "$username" "deploy:$service" "deployment" "not authorized"
    log_error "Not authorized to deploy $service"
    return 1
}

#------------------------------------------------------------------------------
# Check rollback permission
#------------------------------------------------------------------------------
rbac_can_rollback() {
    local service="$1"

    local username
    username=$(rbac_current_user)

    if rbac_has_permission "$username" "rollback:$service"; then
        return 0
    fi

    if rbac_has_permission "$username" "rollback:all"; then
        return 0
    fi

    rbac_audit "DENY" "$username" "rollback:$service" "rollback" "not authorized"
    log_error "Not authorized to rollback $service"
    return 1
}
