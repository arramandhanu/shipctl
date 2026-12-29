#!/usr/bin/env bash
#==============================================================================
# CATALOG.SH - Service Catalog
#
# Provides service catalog functionality for service discovery,
# metadata management, and inventory.
#
# Author: shipctl
# License: MIT
#==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/colors.sh"
source "${SCRIPT_DIR}/history.sh"

#------------------------------------------------------------------------------
# Get catalog directory (runtime evaluation for testability)
#------------------------------------------------------------------------------
catalog_get_dir() {
    echo "${SHIPCTL_CATALOG_DIR:-${HOME}/.shipctl/catalog}"
}

catalog_get_index() {
    echo "$(catalog_get_dir)/services.json"
}

#------------------------------------------------------------------------------
# Initialize catalog directory
#------------------------------------------------------------------------------
catalog_init() {
    local CATALOG_DIR
    CATALOG_DIR=$(catalog_get_dir)
    local CATALOG_INDEX
    CATALOG_INDEX=$(catalog_get_index)

    if [[ ! -d "$CATALOG_DIR" ]]; then
        mkdir -p "$CATALOG_DIR"
    fi
    if [[ ! -f "$CATALOG_INDEX" ]]; then
        echo '{"services":[],"last_updated":""}' > "$CATALOG_INDEX"
    fi
}

#------------------------------------------------------------------------------
# Register a service in the catalog
#------------------------------------------------------------------------------
catalog_register() {
    local service="$1"
    local image="$2"
    local service_name="$3"
    local container_name="${4:-}"
    local health_type="${5:-}"
    local health_port="${6:-}"
    local health_path="${7:-}"
    local endpoints="${8:-}"
    local description="${9:-}"
    local tier="${10:-default}"
    local owner="${11:-}"

    catalog_init

    local CATALOG_INDEX
    CATALOG_INDEX=$(catalog_get_index)

    # Escape JSON special characters in strings
    local escaped_image="${image//\\/\\\\}"
    local escaped_service_name="${service_name//\\/\\\\}"
    local escaped_container_name="${container_name//\\/\\\\}"
    local escaped_description="${description//\\/\\\\}"
    local escaped_owner="${owner//\\/\\\\}"

    # Use jq if available, otherwise use sed
    if command -v jq &>/dev/null; then
        local temp_file="${CATALOG_INDEX}.tmp"
        local timestamp
        timestamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)

        # Build JSON using jq
        local entry_json
        entry_json=$(jq -n \
            --arg name "$service" \
            --arg image "$escaped_image" \
            --arg svc_name "$escaped_service_name" \
            --arg container "$escaped_container_name" \
            --arg health_type "$health_type" \
            --arg health_port "$health_port" \
            --arg health_path "$health_path" \
            --arg desc "$escaped_description" \
            --arg tier "$tier" \
            --arg owner "$escaped_owner" \
            --arg ts "$timestamp" \
            '{
                name: $name,
                image: $image,
                service_name: $svc_name,
                container_name: $container,
                health: { type: $health_type, port: $health_port, path: $health_path },
                endpoints: [],
                description: $desc,
                tier: $tier,
                owner: $owner,
                registered_at: $ts
            }')

        jq --argjson entry "$entry_json" \
           '.services |= (map(select(.name == $entry.name)) + [$entry] | unique_by(.name))' \
           "$CATALOG_INDEX" > "$temp_file" && mv "$temp_file" "$CATALOG_INDEX"
    else
        # Fallback: simple append (may create duplicates)
        local temp_file="${CATALOG_INDEX}.tmp"
        local content
        content=$(cat "$CATALOG_INDEX")
        content="${content%\]}"

        local timestamp
        timestamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)

        local entry_json
        entry_json=$(printf '{"name":"%s","image":"%s","service_name":"%s","container_name":"%s","health":{"type":"%s","port":"%s","path":"%s"},"endpoints":[],"description":"%s","tier":"%s","owner":"%s","registered_at":"%s"}' \
            "$service" "$escaped_image" "$escaped_service_name" "$escaped_container_name" \
            "$health_type" "$health_port" "$health_path" \
            "$escaped_description" "$tier" "$escaped_owner" "$timestamp")

        if [[ "$content" != *"${service}"* ]]; then
            echo "${content},${entry_json}]," >> "$temp_file"
            echo '{"services":[' > "$CATALOG_INDEX"
            cat "$temp_file" | sed 's/^,//' >> "$CATALOG_INDEX"
            rm -f "$temp_file"
        fi
    fi

    log_success "Service registered: ${service}"
}

#------------------------------------------------------------------------------
# Get service from catalog
#------------------------------------------------------------------------------
catalog_get() {
    local service="$1"

    catalog_init

    local CATALOG_INDEX
    CATALOG_INDEX=$(catalog_get_index)

    if command -v jq &>/dev/null; then
        jq -r ".services[] | select(.name == \"${service}\")" "$CATALOG_INDEX" 2>/dev/null
    else
        grep -A20 "\"name\": \"${service}\"" "$CATALOG_INDEX" 2>/dev/null | head -20
    fi
}

#------------------------------------------------------------------------------
# List all services in catalog
#------------------------------------------------------------------------------
catalog_list() {
    local format="${1:-table}"  # table, json, yaml

    catalog_init

    local CATALOG_INDEX
    CATALOG_INDEX=$(catalog_get_index)

    if [[ "$format" == "json" ]]; then
        cat "$CATALOG_INDEX"
        return 0
    fi

    local services
    services=$(cat "$CATALOG_INDEX")

    if [[ "$format" == "yaml" ]]; then
        if command -v jq &>/dev/null; then
            jq -r '.services[] | to_entries | map("  \(.key): \(.value)") | add' "$CATALOG_INDEX"
        else
            echo "$services" | grep -o '"[^"]*": "[^"]*"' | sed 's/^/  /'
        fi
        return 0
    fi

    # Table format
    echo ""
    printf "%-20s %-30s %-15s %-10s %-10s\n" \
        "SERVICE" "IMAGE" "HEALTH" "TIER" "STATUS"
    printf "%-20s %-30s %-15s %-10s %-10s\n" \
        "──────────────────" "──────────────────────────────" "───────────────" "──────────" "──────────"

    if command -v jq &>/dev/null; then
        local count=0
        while IFS= read -r svc; do
            local name image health_type health_port tier
            name=$(echo "$svc" | jq -r '.name // "N/A"')
            image=$(echo "$svc" | jq -r '.image // "N/A"')
            health_type=$(echo "$svc" | jq -r '.health.type // "N/A"')
            health_port=$(echo "$svc" | jq -r '.health.port // "N/A"')
            tier=$(echo "$svc" | jq -r '.tier // "default"')

            local health_info="${health_type:-none}"
            if [[ -n "$health_port" && "$health_port" != "null" ]]; then
                health_info="${health_type}:${health_port}"
            fi

            # Get last status from history
            local last_status
            last_status=$(history_last "$name" 2>/dev/null | grep -o '"status":"[^"]*"' | cut -d'"' -f4 || echo "unknown")

            local status_colored
            case "$last_status" in
                success) status_colored="\033[0;32m${last_status}\033[0m" ;;
                failure) status_colored="\033[0;31m${last_status}\033[0m" ;;
                rollback) status_colored="\033[1;33m${last_status}\033[0m" ;;
                *) status_colored="\033[90m${last_status}\033[0m" ;;
            esac

            printf "%-20s %-30s %-15s %-10s %-10b\n" \
                "$name" "$image" "$health_info" "$tier" "$status_colored"
            ((count++)) || true
        done < <(jq -c '.services[]' "$CATALOG_INDEX" 2>/dev/null)

        if ((count == 0)); then
            echo -e "${GRAY}No services registered in catalog${RESET}"
        fi
    else
        echo -e "${GRAY}Install jq for full catalog functionality${RESET}"
        grep -oE '"name"[[:space:]]*:[[:space:]]*"[^"]*"' "$CATALOG_INDEX" | while read -r line; do
            echo "$line" | sed -E 's/"name"[[:space:]]*:[[:space:]]*"//;s/"$//'
        done
    fi

    echo ""
}

#------------------------------------------------------------------------------
# Update service in catalog
#------------------------------------------------------------------------------
catalog_update() {
    local service="$1"
    shift
    local key="$1"
    local value="$2"

    catalog_init

    local CATALOG_INDEX
    CATALOG_INDEX=$(catalog_get_index)

    if command -v jq &>/dev/null; then
        local temp_file="${CATALOG_INDEX}.tmp"
        jq --arg name "$service" --arg key "$key" --arg value "$value" \
           '(.services[] | select(.name == $name))[$key] = $value' \
           "$CATALOG_INDEX" > "$temp_file" && mv "$temp_file" "$CATALOG_INDEX"
        log_success "Updated ${service}.${key}"
    else
        log_error "jq required for catalog updates"
        return 1
    fi
}

#------------------------------------------------------------------------------
# Remove service from catalog
#------------------------------------------------------------------------------
catalog_unregister() {
    local service="$1"

    catalog_init

    local CATALOG_INDEX
    CATALOG_INDEX=$(catalog_get_index)

    if command -v jq &>/dev/null; then
        local temp_file="${CATALOG_INDEX}.tmp"
        jq --arg name "$service" \
           '.services |= map(select(.name != $name))' \
           "$CATALOG_INDEX" > "$temp_file" && mv "$temp_file" "$CATALOG_INDEX"
        log_success "Service unregistered: ${service}"
    else
        log_error "jq required for catalog operations"
        return 1
    fi
}

#------------------------------------------------------------------------------
# Search catalog
#------------------------------------------------------------------------------
catalog_search() {
    local query="$1"

    catalog_init

    local CATALOG_INDEX
    CATALOG_INDEX=$(catalog_get_index)

    echo ""
    echo -e "${BOLD}Search results for: ${query}${RESET}"
    echo ""

    if command -v jq &>/dev/null; then
        local results
        results=$(jq --arg q "$query" \
            '[.services[] | select(
                (.name | contains($q)) or
                (.description | contains($q)) or
                (.owner | contains($q)) or
                (.tier | contains($q)) or
                (.image | contains($q))
            )]' \
            "$CATALOG_INDEX" 2>/dev/null)

        local count
        count=$(echo "$results" | jq 'length')

        if ((count > 0)); then
            echo "$results" | jq -r '.[] | "  \(.name) - \(.description // .image)"'
        else
            echo -e "${GRAY}No matching services found${RESET}"
        fi
    else
        grep -i "$query" "$CATALOG_INDEX" | head -5
    fi

    echo ""
}

#------------------------------------------------------------------------------
# Sync catalog from config
#------------------------------------------------------------------------------
catalog_sync() {
    local config_file="${1:-}"

    if [[ -z "$config_file" ]]; then
        config_file=$(resolve_config_path 2>/dev/null || echo "")
    fi

    if [[ -z "$config_file" || ! -f "$config_file" ]]; then
        log_error "No configuration file found"
        return 1
    fi

    source "$config_file"

    echo ""
    echo -e "${BOLD}Syncing catalog from ${config_file}${RESET}"
    echo ""

    IFS=',' read -ra services <<< "$SERVICES"
    local count=0

    for service in "${services[@]}"; do
        local upper_service
        upper_service=$(echo "$service" | tr '[:lower:]' '[:upper:]' | tr '-' '_')

        local image_var="${upper_service}_IMAGE"
        local image="${!image_var:-}"

        local svc_name_var="${upper_service}_SERVICE_NAME"
        local service_name="${!svc_name_var:-}"

        local container_var="${upper_service}_CONTAINER_NAME"
        local container_name="${!container_var:-}"

        local health_type_var="${upper_service}_HEALTH_TYPE"
        local health_type="${!health_type_var:-}"

        local health_port_var="${upper_service}_HEALTH_PORT"
        local health_port="${!health_port_var:-}"

        local health_path_var="${upper_service}_HEALTH_PATH"
        local health_path="${!health_path_var:-}"

        local desc_var="${upper_service}_DESCRIPTION"
        local description="${!desc_var:-}"

        local tier_var="${upper_service}_TIER"
        local tier="${!tier_var:-default}"

        local owner_var="${upper_service}_OWNER"
        local owner="${!owner_var:-}"

        if [[ -n "$image" ]]; then
            catalog_register "$service" "$image" "$service_name" "$container_name" \
                           "$health_type" "$health_port" "$health_path" \
                           "[]" "$description" "$tier" "$owner"
            ((count++)) || true
        fi
    done

    echo ""
    log_success "Synced ${count} services to catalog"
}

#------------------------------------------------------------------------------
# Export catalog
#------------------------------------------------------------------------------
catalog_export() {
    local format="${1:-json}"
    local output_file="${2:-}"

    catalog_init

    local CATALOG_INDEX
    CATALOG_INDEX=$(catalog_get_index)

    if [[ -n "$output_file" ]]; then
        if [[ "$format" == "json" ]]; then
            cat "$CATALOG_INDEX" > "$output_file"
        elif [[ "$format" == "yaml" ]]; then
            if command -v jq &>/dev/null; then
                jq -r '.services[] | to_entries | map("  \(.key): \(.value)") | add' "$CATALOG_INDEX" > "$output_file"
            else
                log_error "jq required for YAML export"
                return 1
            fi
        fi
        log_success "Catalog exported to ${output_file}"
    else
        if [[ "$format" == "json" ]]; then
            cat "$CATALOG_INDEX"
        fi
    fi
}
