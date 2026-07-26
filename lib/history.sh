#!/usr/bin/env bash
#==============================================================================
# HISTORY.SH - Deployment history tracking
#
# Features:
# - Rollback history (last 5 versions per service)
# - Full deployment log with JSON entries
# - Statistics and filtering
#
# Storage: ~/.shipctl/history.log (one JSON line per deployment)
# Rollbacks: ~/.shipctl/rollbacks/<service> (last 5 versions)
#
# Author: shipctl
# License: MIT
#==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/colors.sh"

# History configuration
HISTORY_DIR="${SHIPCTL_HISTORY_DIR:-${HOME}/.shipctl}"
HISTORY_FILE="${HISTORY_DIR}/history.log"
HISTORY_MAX_ENTRIES="${SHIPCTL_HISTORY_MAX_ENTRIES:-500}"
ROLLBACK_DIR="${HISTORY_DIR}/rollbacks"
ROLLBACK_MAX="${SHIPCTL_ROLLBACK_MAX:-5}"  # Keep last 5 versions

#------------------------------------------------------------------------------
# Initialize history directory
#------------------------------------------------------------------------------
history_init() {
    if [[ ! -d "$HISTORY_DIR" ]]; then
        mkdir -p "$HISTORY_DIR"
    fi
    if [[ ! -f "$HISTORY_FILE" ]]; then
        touch "$HISTORY_FILE"
    fi
}

#------------------------------------------------------------------------------
# Initialize rollback directory for a service
#------------------------------------------------------------------------------
rollback_init() {
    local service="$1"
    mkdir -p "${ROLLBACK_DIR}/${service}"
}

#------------------------------------------------------------------------------
# Save rollback entry (stores image:tag for rollback)
#------------------------------------------------------------------------------
rollback_save() {
    local service="$1"
    local image="$2"
    local tag="$3"

    rollback_init "$service"

    local timestamp
    timestamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)

    # Create entry with metadata
    local entry="${image}:${tag}|${timestamp}"

    # Add to front of history file
    local service_rollback_file="${ROLLBACK_DIR}/${service}/history"
    local temp_file="${service_rollback_file}.tmp"

    # Keep last N entries
    {
        echo "$entry"
        if [[ -f "$service_rollback_file" ]]; then
            head -n $((ROLLBACK_MAX - 1)) "$service_rollback_file"
        fi
    } > "$temp_file"

    mv "$temp_file" "$service_rollback_file"
}

#------------------------------------------------------------------------------
# Get rollback entries for a service
#------------------------------------------------------------------------------
rollback_list() {
    local service="$1"

    local rollback_file="${ROLLBACK_DIR}/${service}/history"
    if [[ ! -f "$rollback_file" ]]; then
        echo ""
        return
    fi

    cat "$rollback_file"
}

#------------------------------------------------------------------------------
# Get specific rollback version
#------------------------------------------------------------------------------
rollback_get() {
    local service="$1"
    local index="${2:-1}"  # 1 = most recent

    local rollback_file="${ROLLBACK_DIR}/${service}/history"
    if [[ ! -f "$rollback_file" ]]; then
        return 1
    fi

    sed -n "${index}p" "$rollback_file" 2>/dev/null | cut -d'|' -f1
}

#------------------------------------------------------------------------------
# Show rollback history for a service
#------------------------------------------------------------------------------
rollback_show() {
    local service="$1"

    echo ""
    echo -e "${BOLD}Rollback History: ${service}${RESET}"
    echo "────────────────────────────────────────────"

    local entries
    entries=$(rollback_list "$service")

    if [[ -z "$entries" ]]; then
        echo -e "${GRAY}No rollback history${RESET}"
        echo ""
        return
    fi

    local i=0
    while IFS='|' read -r entry timestamp; do
        [[ -z "$entry" ]] && continue
        ((i++)) || true

        local image tag
        image="${entry%%:*}"
        tag="${entry#*:}"

        local age=""
        if [[ -n "$timestamp" ]]; then
            age="($(date -d "${timestamp}" 2>/dev/null || echo "$timestamp"))"
        fi

        if [[ $i -eq 1 ]]; then
            echo -e "  ${GREEN}▸${RESET} ${i}. ${tag} ${GRAY}(current)${RESET}"
        else
            echo -e "  ${i}. ${tag} ${GRAY}${age}${RESET}"
        fi
    done <<< "$entries"

    echo ""
    echo -e "${GRAY}Rollback with: shipctl ${service} --rollback --to <number>${RESET}"
    echo ""
}

#------------------------------------------------------------------------------
# Record a deployment event
#
# Usage: history_record <service> <status> <environment> [image_tag] [duration_secs]
#------------------------------------------------------------------------------
history_record() {
    local service="$1"
    local status="$2"
    local environment="$3"
    local image_tag="${4:-}"
    local duration="${5:-0}"

    history_init

    # Save rollback entry on success
    if [[ "$status" == "success" ]] && [[ -n "$image_tag" ]]; then
        local image
        image=$(echo "$image_tag" | sed 's/:.*//')
        local tag
        tag=$(echo "$image_tag" | sed 's/.*://')
        rollback_save "$service" "$image" "$tag"
    fi

    local timestamp
    timestamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)

    local git_branch="unknown"
    local git_commit="unknown"
    local git_author="unknown"
    if command -v git &>/dev/null; then
        git_branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "unknown")
        git_commit=$(git rev-parse --short HEAD 2>/dev/null || echo "unknown")
        git_author=$(git config user.name 2>/dev/null || echo "unknown")
    fi

    local hostname
    hostname=$(hostname 2>/dev/null || echo "unknown")

    # Write JSON line
    printf '{"timestamp":"%s","service":"%s","status":"%s","environment":"%s","image_tag":"%s","duration":%s,"git_branch":"%s","git_commit":"%s","git_author":"%s","hostname":"%s"}\n' \
        "$timestamp" \
        "$service" \
        "$status" \
        "$environment" \
        "$image_tag" \
        "$duration" \
        "$git_branch" \
        "$git_commit" \
        "$git_author" \
        "$hostname" \
        >> "$HISTORY_FILE"

    # Rotate if exceeds max entries
    history_rotate
}

#------------------------------------------------------------------------------
# Rotate history file (keep latest N entries)
#------------------------------------------------------------------------------
history_rotate() {
    local line_count
    line_count=$(wc -l < "$HISTORY_FILE" | tr -d ' ')

    if [[ $line_count -gt $HISTORY_MAX_ENTRIES ]]; then
        local keep=$((HISTORY_MAX_ENTRIES / 2))
        local temp_file="${HISTORY_FILE}.tmp"
        tail -n "$keep" "$HISTORY_FILE" > "$temp_file"
        mv "$temp_file" "$HISTORY_FILE"
        log_info "History rotated: kept last ${keep} entries"
    fi
}

#------------------------------------------------------------------------------
# Show deployment history
#
# Usage: history_show [options]
#   --service NAME     Filter by service
#   --env ENV          Filter by environment
#   --status STATUS    Filter by status
#   --last N           Show last N entries (default: 20)
#   --json             Output as raw JSON
#------------------------------------------------------------------------------
history_show() {
    local filter_service=""
    local filter_env=""
    local filter_status=""
    local last_n=20
    local raw_json=false

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --service)  filter_service="$2"; shift 2 ;;
            --env)      filter_env="$2"; shift 2 ;;
            --status)   filter_status="$2"; shift 2 ;;
            --last)     last_n="$2"; shift 2 ;;
            --json)     raw_json=true; shift ;;
            *)          shift ;;
        esac
    done

    history_init

    if [[ ! -s "$HISTORY_FILE" ]]; then
        echo "No deployment history found."
        return 0
    fi

    local entries
    entries=$(tail -n "$last_n" "$HISTORY_FILE")

    # Apply filters
    if [[ -n "$filter_service" ]]; then
        entries=$(echo "$entries" | grep "\"service\":\"${filter_service}\"" || true)
    fi
    if [[ -n "$filter_env" ]]; then
        entries=$(echo "$entries" | grep "\"environment\":\"${filter_env}\"" || true)
    fi
    if [[ -n "$filter_status" ]]; then
        entries=$(echo "$entries" | grep "\"status\":\"${filter_status}\"" || true)
    fi

    if [[ -z "$entries" ]]; then
        echo "No matching deployments found."
        return 0
    fi

    if [[ "$raw_json" == "true" ]]; then
        echo "$entries"
        return 0
    fi

    # Pretty print
    echo ""
    printf "%-20s %-15s %-10s %-12s %-15s %-10s\n" \
        "TIMESTAMP" "SERVICE" "STATUS" "ENVIRONMENT" "TAG" "DURATION"
    printf "%-20s %-15s %-10s %-12s %-15s %-10s\n" \
        "─────────────────" "──────────────" "─────────" "───────────" "───────────────" "─────────"

    while IFS= read -r line; do
        [[ -z "$line" ]] && continue

        # Parse JSON fields
        local ts svc stat env tag dur
        ts=$(echo "$line" | grep -o '"timestamp":"[^"]*"' | cut -d'"' -f4)
        svc=$(echo "$line" | grep -o '"service":"[^"]*"' | cut -d'"' -f4)
        stat=$(echo "$line" | grep -o '"status":"[^"]*"' | cut -d'"' -f4)
        env=$(echo "$line" | grep -o '"environment":"[^"]*"' | cut -d'"' -f4)
        tag=$(echo "$line" | grep -o '"image_tag":"[^"]*"' | cut -d'"' -f4)
        dur=$(echo "$line" | grep -o '"duration":[0-9]*' | cut -d: -f2)

        # Short timestamp
        local short_ts="${ts%T*} ${ts#*T}"
        short_ts="${short_ts%Z}"

        # Format duration
        local dur_fmt="${dur}s"
        if [[ "$dur" -gt 60 ]]; then
            dur_fmt="$((dur / 60))m $((dur % 60))s"
        fi

        # Color status
        local stat_colored
        case "$stat" in
            success)  stat_colored="\033[0;32m${stat}\033[0m" ;;
            failure)  stat_colored="\033[0;31m${stat}\033[0m" ;;
            rollback) stat_colored="\033[1;33m${stat}\033[0m" ;;
            *)        stat_colored="$stat" ;;
        esac

        printf "%-20s %-15s %-10b %-12s %-15s %-10s\n" \
            "$short_ts" "$svc" "$stat_colored" "$env" "${tag:-N/A}" "$dur_fmt"
    done <<< "$entries"

    echo ""
}

#------------------------------------------------------------------------------
# Get last deployment info for a service
#------------------------------------------------------------------------------
history_last() {
    local service="$1"
    local environment="${2:-}"

    history_init

    if [[ ! -s "$HISTORY_FILE" ]]; then
        return 1
    fi

    local pattern="\"service\":\"${service}\""
    if [[ -n "$environment" ]]; then
        pattern+=".*\"environment\":\"${environment}\""
    fi

    grep "$pattern" "$HISTORY_FILE" | tail -1
}

#------------------------------------------------------------------------------
# Count deployments by service
#------------------------------------------------------------------------------
history_stats() {
    history_init

    if [[ ! -s "$HISTORY_FILE" ]]; then
        echo "No deployment history found."
        return 0
    fi

    echo ""
    echo "Deployment Statistics"
    echo "════════════════════════════════════════"

    local total
    total=$(wc -l < "$HISTORY_FILE" | tr -d ' ')
    echo "  Total deployments: $total"

    local success fail
    success=$(grep -c '"status":"success"' "$HISTORY_FILE" || echo "0")
    fail=$(grep -c '"status":"failure"' "$HISTORY_FILE" || echo "0")

    echo -e "  Successful: \033[0;32m${success}\033[0m"
    echo -e "  Failed:     \033[0;31m${fail}\033[0m"

    if [[ $total -gt 0 ]]; then
        local rate=$(( (success * 100) / total ))
        echo "  Success rate: ${rate}%"
    fi

    echo ""
    echo "By Service:"
    echo "────────────────────────────────────────"

    grep -o '"service":"[^"]*"' "$HISTORY_FILE" | sort | uniq -c | sort -rn | while read -r count svc_json; do
        local svc_name
        svc_name=$(echo "$svc_json" | cut -d'"' -f4)
        printf "  %-20s %s deployments\n" "$svc_name" "$count"
    done

    echo ""
}

#------------------------------------------------------------------------------
# Clear deployment history
#------------------------------------------------------------------------------
history_clear() {
    history_init
    > "$HISTORY_FILE"
    log_info "Deployment history cleared"
}
