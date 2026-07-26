#!/usr/bin/env bash
#==============================================================================
# DASHBOARD.SH - Real-time Deployment Dashboard
#
# Provides a visual dashboard showing:
# - Service deployment status
# - Recent activity
# - Health indicators
# - Quick actions
#
# Author: shipctl
# License: MIT
#==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/colors.sh"
source "${SCRIPT_DIR}/history.sh"

# Dashboard refresh interval (seconds)
DASHBOARD_REFRESH="${DASHBOARD_REFRESH:-5}"

#------------------------------------------------------------------------------
# Draw horizontal line
#------------------------------------------------------------------------------
draw_line() {
    local char="${1:-─}"
    local width="${2:-50}"
    printf "%${width}s" | tr ' ' "$char"
}

#------------------------------------------------------------------------------
# Format timestamp
#------------------------------------------------------------------------------
format_time() {
    local ts="$1"
    if [[ -z "$ts" ]]; then
        echo "N/A"
        return
    fi

    # Try to parse as Unix timestamp
    local seconds
    seconds=$(date -j -f "%Y-%m-%dT%H:%M:%SZ" "$ts" +%s 2>/dev/null) || \
    seconds=$(date -j -f "%Y-%m-%d %H:%M:%S" "$ts" +%s 2>/dev/null) || \
    seconds=$(echo "$ts" | grep -o '[0-9]\+' | head -1) || \
    seconds="0"

    local now
    now=$(date +%s)

    local diff=$((now - seconds))

    if ((diff < 60)); then
        echo "${diff}s ago"
    elif ((diff < 3600)); then
        echo "$((diff / 60))m ago"
    elif ((diff < 86400)); then
        echo "$((diff / 3600))h ago"
    else
        echo "$((diff / 86400))d ago"
    fi
}

#------------------------------------------------------------------------------
# Get status color
#------------------------------------------------------------------------------
status_color() {
    local status="$1"
    case "$status" in
        success|healthy|deployed) echo "$GREEN" ;;
        failure|failed|error) echo "$RED" ;;
        running|in_progress) echo "$YELLOW" ;;
        rollback) echo "$MAGENTA" ;;
        *) echo "$GRAY" ;;
    esac
}

#------------------------------------------------------------------------------
# Show header
#------------------------------------------------------------------------------
show_header() {
    clear
    echo -e "${BOLD}${CYAN}"
    echo "  ╔$(draw_line '═' 48)╗"
    echo "  ║           shipctl Deployment Dashboard            ║"
    echo "  ╚$(draw_line '═' 48)╝${RESET}"
    echo ""
    echo -e "  ${GRAY}Generated: $(date '+%Y-%m-%d %H:%M:%S')${RESET}"
    echo ""
}

#------------------------------------------------------------------------------
# Show services overview
#------------------------------------------------------------------------------
show_services() {
    local services="$1"

    echo -e "${BOLD}${CYAN}━━━ Services ━━━${RESET}"
    echo ""

    if [[ -z "$services" ]]; then
        echo -e "  ${GRAY}No services configured${RESET}"
        return
    fi

    printf "  %-15s %-12s %-10s %-15s %s\n" "SERVICE" "STATUS" "ENV" "DEPLOYED" "IMAGE"
    echo -e "  ${GRAY}$(draw_line '─' 80)${RESET}"

    for service in $services; do
        local last
        last=$(history_last "$service" 2>/dev/null)

        if [[ -n "$last" ]]; then
            local status image_tag timestamp
            status=$(echo "$last" | grep -o '"status":"[^"]*"' | cut -d'"' -f4 || echo "unknown")
            image_tag=$(echo "$last" | grep -o '"image_tag":"[^"]*"' | cut -d'"' -f4 || echo "")
            timestamp=$(echo "$last" | grep -o '"timestamp":"[^"]*"' | cut -d'"' -f4 || echo "")

            local color
            color=$(status_color "$status")
            local short_tag="${image_tag##*:}"
            [[ ${#short_tag} -gt 20 ]] && short_tag="${short_tag:0:17}..."

            printf "  %-15s ${color}%-12s${RESET} %-10s %-15s %s\n" \
                "$service" "$status" "${ENVIRONMENT:-prod}" "$(format_time "$timestamp")" "$short_tag"
        else
            printf "  %-15s ${GRAY}%-12s${RESET} %-10s %-15s %s\n" \
                "$service" "not deployed" "-" "-"
        fi
    done

    echo ""
}

#------------------------------------------------------------------------------
# Show recent activity
#------------------------------------------------------------------------------
show_activity() {
    local limit="${1:-10}"

    echo -e "${BOLD}${CYAN}━━━ Recent Activity ━━━${RESET}"
    echo ""

    local entries
    entries=$(history_list "" "$limit" 2>/dev/null)

    if [[ -z "$entries" ]]; then
        echo -e "  ${GRAY}No recent activity${RESET}"
        return
    fi

    printf "  %-15s %-10s %-8s %s\n" "SERVICE" "STATUS" "TIME" "IMAGE TAG"
    echo -e "  ${GRAY}$(draw_line '─' 65)${RESET}"

    echo "$entries" | head -"$limit" | while IFS= read -r entry; do
        local service status timestamp image_tag
        service=$(echo "$entry" | grep -o '"service":"[^"]*"' | cut -d'"' -f4 || echo "?")
        status=$(echo "$entry" | grep -o '"status":"[^"]*"' | cut -d'"' -f4 || echo "?")
        timestamp=$(echo "$entry" | grep -o '"timestamp":"[^"]*"' | cut -d'"' -f4 || echo "")
        image_tag=$(echo "$entry" | grep -o '"image_tag":"[^"]*"' | cut -d'"' -f4 || echo "")

        local color
        color=$(status_color "$status")

        local short_tag="${image_tag##*:}"
        [[ ${#short_tag} -gt 25 ]] && short_tag="${short_tag:0:22}..."

        printf "  %-15s ${color}%-10s${RESET} %-8s %s\n" \
            "$service" "$status" "$(format_time "$timestamp")" "$short_tag"
    done

    echo ""
}

#------------------------------------------------------------------------------
# Show rollback snapshots
#------------------------------------------------------------------------------
show_rollbacks() {
    echo -e "${BOLD}${CYAN}━━━ Rollback History ━━━${RESET}"
    echo ""
    echo -e "  ${GRAY}Last 5 versions per service${RESET}"
    echo ""
}

#------------------------------------------------------------------------------
# Show system health
#------------------------------------------------------------------------------
show_health() {
    echo -e "${BOLD}${CYAN}━━━ System Health ━━━${RESET}"
    echo ""

    # Docker
    if command -v docker &>/dev/null; then
        if docker info &>/dev/null; then
            echo -e "  ${GREEN}✓${RESET} Docker"
        else
            echo -e "  ${RED}✗${RESET} Docker (not running)"
        fi
    else
        echo -e "  ${GRAY}─${RESET} Docker (not installed)"
    fi

    # kubectl
    if command -v kubectl &>/dev/null; then
        echo -e "  ${GREEN}✓${RESET} kubectl"
    else
        echo -e "  ${GRAY}─${RESET} kubectl (not installed)"
    fi

    # helm
    if command -v helm &>/dev/null; then
        echo -e "  ${GREEN}✓${RESET} Helm"
    else
        echo -e "  ${GRAY}─${RESET} Helm (not installed)"
    fi

    echo ""
}

#------------------------------------------------------------------------------
# Show quick actions
#------------------------------------------------------------------------------
show_actions() {
    echo -e "${BOLD}${CYAN}━━━ Quick Actions ━━━${RESET}"
    echo ""
    echo -e "  ${CYAN}[D]${RESET} Deploy all services"
    echo -e "  ${CYAN}[P]${RESET} Parallel deploy"
    echo -e "  ${CYAN}[G]${RESET} GitOps sync"
    echo -e "  ${CYAN}[R]${RESET} Rollback last"
    echo -e "  ${CYAN}[S]${RESET} Refresh"
    echo -e "  ${CYAN}[Q]${RESET} Quit"
    echo ""
}

#------------------------------------------------------------------------------
# One-shot dashboard
#------------------------------------------------------------------------------
dashboard_show() {
    show_header

    # Load config if available
    local services=""
    if [[ -f "shipctl.yaml" ]] || [[ -f "deploy.env" ]]; then
        source "${SCRIPT_DIR}/config.sh" 2>/dev/null
        if config_load 2>/dev/null; then
            services=$(config_get_services 2>/dev/null)
            [[ -z "$services" ]] && services="${SERVICES:-}"
        fi
    fi

    show_services "$services"
    show_activity 8
    show_health
    show_actions
}

#------------------------------------------------------------------------------
# Interactive dashboard
#------------------------------------------------------------------------------
dashboard_interactive() {
    local running=true

    while [[ "$running" == "true" ]]; do
        dashboard_show

        echo -n "  Action [D/P/G/R/S/Q]: "
        read -r action

        case "$action" in
            d|D)
                echo ""
                echo -e "${YELLOW}Deploying all services...${RESET}"
                # Would call deploy
                sleep 2
                ;;
            p|P)
                echo ""
                echo -e "${YELLOW}Parallel deploy...${RESET}"
                sleep 2
                ;;
            g|G)
                echo ""
                echo -e "${YELLOW}GitOps sync...${RESET}"
                sleep 2
                ;;
            r|R)
                echo ""
                echo -e "${YELLOW}Rollback...${RESET}"
                sleep 2
                ;;
            s|S)
                # Refresh
                continue
                ;;
            q|Q)
                running=false
                ;;
            *)
                # Refresh
                ;;
        esac
    done

    clear
}

#------------------------------------------------------------------------------
# Compact status view
#------------------------------------------------------------------------------
dashboard_compact() {
    local services="${1:-}"

    if [[ -z "$services" ]]; then
        if [[ -f "shipctl.yaml" ]]; then
            source "${SCRIPT_DIR}/config.sh" 2>/dev/null
            config_load 2>/dev/null
            services=$(config_get_services 2>/dev/null)
        fi
        [[ -z "$services" ]] && services="${SERVICES:-}"
    fi

    local status_line=""

    for service in $services; do
        local last
        last=$(history_last "$service" 2>/dev/null)

        if [[ -n "$last" ]]; then
            local status
            status=$(echo "$last" | grep -o '"status":"[^"]*"' | cut -d'"' -f4 || echo "?")
            local color
            color=$(status_color "$status")

            case "$status" in
                success|deployed) status_line+="${color}●${RESET} " ;;
                failure|failed) status_line+="${color}✗${RESET} " ;;
                rollback) status_line+="${color}↺${RESET} " ;;
                *) status_line+="${GRAY}○${RESET} " ;;
            esac
        else
            status_line+="${GRAY}○${RESET} "
        fi
    done

    echo -e "Services: $status_line"
}
