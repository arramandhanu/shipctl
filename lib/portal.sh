#!/usr/bin/env bash
#==============================================================================
# PORTAL.SH - Developer Portal (Local Web UI)
#
# Provides a local web UI for:
# - Service catalog browsing
# - Deployment status dashboard
# - Deployment history
# - Quick deployment actions
#
# Author: shipctl
# License: MIT
#==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/colors.sh"
source "${SCRIPT_DIR}/history.sh"
source "${SCRIPT_DIR}/catalog.sh"

# Portal configuration
PORTAL_PORT="${SHIPCTL_PORTAL_PORT:-8080}"
PORTAL_HOST="${SHIPCTL_PORTAL_HOST:-localhost}"
PORTAL_DIR="${SHIPCTL_PORTAL_DIR:-${HOME}/.shipctl/portal}"

#------------------------------------------------------------------------------
# Generate HTML dashboard
#------------------------------------------------------------------------------
portal_generate_html() {
    local title="${1:-shipctl Dashboard}"
    local content="${2:-}"

    cat <<HTML
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>$title</title>
    <style>
        * { margin: 0; padding: 0; box-sizing: border-box; }
        body {
            font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
            background: #0f172a;
            color: #e2e8f0;
            min-height: 100vh;
        }
        .container { max-width: 1200px; margin: 0 auto; padding: 20px; }
        header {
            background: linear-gradient(135deg, #1e293b 0%, #334155 100%);
            padding: 30px 20px;
            border-bottom: 1px solid #475569;
        }
        header h1 { color: #38bdf8; font-size: 28px; }
        header p { color: #94a3b8; margin-top: 8px; }
        .card {
            background: #1e293b;
            border-radius: 12px;
            padding: 24px;
            margin: 20px 0;
            border: 1px solid #334155;
        }
        .card h2 { color: #38bdf8; margin-bottom: 16px; font-size: 18px; }
        .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(300px, 1fr)); gap: 20px; }
        .stat {
            background: #334155;
            padding: 20px;
            border-radius: 8px;
            text-align: center;
        }
        .stat-value { font-size: 36px; font-weight: bold; color: #38bdf8; }
        .stat-label { color: #94a3b8; margin-top: 8px; }
        table { width: 100%; border-collapse: collapse; }
        th, td {
            padding: 12px;
            text-align: left;
            border-bottom: 1px solid #334155;
        }
        th { color: #38bdf8; font-weight: 600; }
        .status-success { color: #22c55e; }
        .status-failure { color: #ef4444; }
        .status-rollback { color: #f59e0b; }
        .status-unknown { color: #94a3b8; }
        .btn {
            background: #38bdf8;
            color: #0f172a;
            padding: 8px 16px;
            border: none;
            border-radius: 6px;
            cursor: pointer;
            font-weight: 600;
            text-decoration: none;
            display: inline-block;
        }
        .btn:hover { background: #0ea5e9; }
        .nav {
            display: flex;
            gap: 16px;
            margin: 20px 0;
        }
        .nav a {
            color: #38bdf8;
            text-decoration: none;
            padding: 8px 16px;
            border-radius: 6px;
            background: #334155;
        }
        .nav a:hover { background: #475569; }
        .badge {
            display: inline-block;
            padding: 4px 8px;
            border-radius: 4px;
            font-size: 12px;
            font-weight: 600;
        }
        .badge-success { background: #22c55e20; color: #22c55e; }
        .badge-failure { background: #ef444420; color: #ef4444; }
        .badge-rollback { background: #f59e0b20; color: #f59e0b; }
        pre { background: #0f172a; padding: 16px; border-radius: 8px; overflow-x: auto; }
        code { color: #38bdf8; }
    </style>
</head>
<body>
    <header>
        <div class="container">
            <h1>🚀 shipctl Dashboard</h1>
            <p>Developer Portal for Deployment Management</p>
        </div>
    </header>
    <div class="container">
        <nav class="nav">
            <a href="/">📊 Dashboard</a>
            <a href="/catalog">📋 Catalog</a>
            <a href="/history">📜 History</a>
            <a href="/services">🔧 Services</a>
        </nav>
        $content
    </div>
    <script>
        // Auto-refresh every 30 seconds
        setTimeout(() => location.reload(), 30000);
    </script>
</body>
</html>
HTML
}

#------------------------------------------------------------------------------
# Generate dashboard page
#------------------------------------------------------------------------------
portal_dashboard() {
    local stats
    stats=$(history_stats 2>/dev/null | tail -10)

    local recent_deploys
    recent_deploys=$(history_show --json --last 10 2>/dev/null)

    local service_count=0
    local success_count=0
    local fail_count=0

    if [[ -f "${HOME}/.shipctl/catalog/services.json" ]] && command -v jq &>/dev/null; then
        service_count=$(jq '.services | length' "${HOME}/.shipctl/catalog/services.json" 2>/dev/null || echo "0")
    fi

    if [[ -f "${HOME}/.shipctl/history.log" ]]; then
        success_count=$(grep -c '"status":"success"' "${HOME}/.shipctl/history.log" 2>/dev/null || echo "0")
        fail_count=$(grep -c '"status":"failure"' "${HOME}/.shipctl/history.log" 2>/dev/null || echo "0")
    fi

    local total_deploys=$((success_count + fail_count))
    local success_rate=0
    if ((total_deploys > 0)); then
        success_rate=$((success_count * 100 / total_deploys))
    fi

    portal_generate_html "shipctl Dashboard" <<HTML
        <div class="grid">
            <div class="card">
                <div class="stat">
                    <div class="stat-value">$service_count</div>
                    <div class="stat-label">Services</div>
                </div>
            </div>
            <div class="card">
                <div class="stat">
                    <div class="stat-value">$total_deploys</div>
                    <div class="stat-label">Total Deployments</div>
                </div>
            </div>
            <div class="card">
                <div class="stat">
                    <div class="stat-value" style="color: #22c55e;">$success_rate%</div>
                    <div class="stat-label">Success Rate</div>
                </div>
            </div>
            <div class="card">
                <div class="stat">
                    <div class="stat-value" style="color: #ef4444;">$fail_count</div>
                    <div class="stat-label">Failures</div>
                </div>
            </div>
        </div>

        <div class="card">
            <h2>📜 Recent Deployments</h2>
            <table>
                <thead>
                    <tr>
                        <th>Time</th>
                        <th>Service</th>
                        <th>Status</th>
                        <th>Tag</th>
                        <th>Duration</th>
                    </tr>
                </thead>
                <tbody>
HTML

    if [[ -n "$recent_deploys" ]]; then
        echo "$recent_deploys" | while IFS= read -r line; do
            local ts svc stat tag dur
            ts=$(echo "$line" | grep -o '"timestamp":"[^"]*"' | cut -d'"' -f4 | sed 's/T/ /;s/Z//')
            svc=$(echo "$line" | grep -o '"service":"[^"]*"' | cut -d'"' -f4)
            stat=$(echo "$line" | grep -o '"status":"[^"]*"' | cut -d'"' -f4)
            tag=$(echo "$line" | grep -o '"image_tag":"[^"]*"' | cut -d'"' -f4)
            dur=$(echo "$line" | grep -o '"duration":[0-9]*' | cut -d: -f2)

            local status_class="status-unknown"
            local badge_class="badge-rollback"
            case "$stat" in
                success) status_class="status-success"; badge_class="badge-success" ;;
                failure) status_class="status-failure"; badge_class="badge-failure" ;;
                rollback) status_class="status-rollback"; badge_class="badge-rollback" ;;
            esac

            echo "<tr>"
            echo "<td>${ts:-N/A}</td>"
            echo "<td>${svc:-unknown}</td>"
            echo "<td><span class=\"badge ${badge_class}\">${stat:-unknown}</span></td>"
            echo "<td>${tag:-N/A}</td>"
            echo "<td>${dur:-0}s</td>"
            echo "</tr>"
        done
    else
        echo "<tr><td colspan=\"5\" style=\"text-align:center;color:#94a3b8;\">No deployments yet</td></tr>"
    fi

    cat <<HTML
                </tbody>
            </table>
        </div>

        <div class="card">
            <h2>⚡ Quick Actions</h2>
            <div style="display: flex; gap: 12px; flex-wrap: wrap;">
                <a href="/doctor" class="btn">🔍 Run Doctor</a>
                <a href="/diff" class="btn">📊 Check Drift</a>
                <a href="/catalog" class="btn">📋 View Catalog</a>
            </div>
        </div>
HTML
}

#------------------------------------------------------------------------------
# Generate catalog page
#------------------------------------------------------------------------------
portal_catalog() {
    local catalog_json=""
    if [[ -f "${HOME}/.shipctl/catalog/services.json" ]]; then
        catalog_json=$(cat "${HOME}/.shipctl/catalog/services.json")
    fi

    portal_generate_html "Service Catalog" <<HTML
        <div class="card">
            <h2>📋 Service Catalog</h2>
            <table>
                <thead>
                    <tr>
                        <th>Service</th>
                        <th>Image</th>
                        <th>Tier</th>
                        <th>Health</th>
                        <th>Status</th>
                    </tr>
                </thead>
                <tbody>
HTML

    if [[ -n "$catalog_json" ]] && command -v jq &>/dev/null; then
        echo "$catalog_json" | jq -r '.services[] | "<tr><td>\(.name)</td><td>\(.image)</td><td>\(.tier // "default")</td><td>\(.health.type // "none")</td><td><span class=\"badge badge-success\">healthy</span></td></tr>"' 2>/dev/null
    else
        echo "<tr><td colspan=\"5\" style=\"text-align:center;color:#94a3b8;\">No services in catalog. Run 'shipctl catalog sync' to populate.</td></tr>"
    fi

    cat <<HTML
                </tbody>
            </table>
        </div>
HTML
}

#------------------------------------------------------------------------------
# Generate history page
#------------------------------------------------------------------------------
portal_history() {
    local history_json
    history_json=$(history_show --json --last 50 2>/dev/null)

    portal_generate_html "Deployment History" <<HTML
        <div class="card">
            <h2>📜 Deployment History</h2>
            <table>
                <thead>
                    <tr>
                        <th>Timestamp</th>
                        <th>Service</th>
                        <th>Environment</th>
                        <th>Status</th>
                        <th>Tag</th>
                        <th>Duration</th>
                    </tr>
                </thead>
                <tbody>
HTML

    if [[ -n "$history_json" ]]; then
        echo "$history_json" | while IFS= read -r line; do
            local ts svc env stat tag dur
            ts=$(echo "$line" | grep -o '"timestamp":"[^"]*"' | cut -d'"' -f4 | sed 's/T/ /;s/Z//')
            svc=$(echo "$line" | grep -o '"service":"[^"]*"' | cut -d'"' -f4)
            env=$(echo "$line" | grep -o '"environment":"[^"]*"' | cut -d'"' -f4)
            stat=$(echo "$line" | grep -o '"status":"[^"]*"' | cut -d'"' -f4)
            tag=$(echo "$line" | grep -o '"image_tag":"[^"]*"' | cut -d'"' -f4)
            dur=$(echo "$line" | grep -o '"duration":[0-9]*' | cut -d: -f2)

            local badge_class="badge-rollback"
            case "$stat" in
                success) badge_class="badge-success" ;;
                failure) badge_class="badge-failure" ;;
            esac

            echo "<tr>"
            echo "<td>${ts:-N/A}</td>"
            echo "<td>${svc:-unknown}</td>"
            echo "<td>${env:-production}</td>"
            echo "<td><span class=\"badge ${badge_class}\">${stat:-unknown}</span></td>"
            echo "<td>${tag:-N/A}</td>"
            echo "<td>${dur:-0}s</td>"
            echo "</tr>"
        done
    else
        echo "<tr><td colspan=\"6\" style=\"text-align:center;color:#94a3b8;\">No deployment history</td></tr>"
    fi

    cat <<HTML
                </tbody>
            </table>
        </div>
HTML
}

#------------------------------------------------------------------------------
# Generate services page
#------------------------------------------------------------------------------
portal_services() {
    portal_generate_html "Services" <<HTML
        <div class="card">
            <h2>🔧 Service Management</h2>
            <p style="color: #94a3b8; margin-bottom: 20px;">
                Use the CLI to manage services:<br>
                <code>shipctl deploy <service></code><br>
                <code>shipctl rollback <service></code><br>
                <code>shipctl status <service></code><br>
                <code>shipctl logs <service></code>
            </p>
        </div>
HTML
}

#------------------------------------------------------------------------------
# Start portal server
#------------------------------------------------------------------------------
portal_start() {
    local port="${PORTAL_PORT}"
    local host="${PORTAL_HOST}"

    echo -e "${BOLD}Starting shipctl Developer Portal...${RESET}"
    echo ""
    echo -e "  ${CYAN}URL:${RESET} http://${host}:${port}"
    echo -e "  ${CYAN}Press Ctrl+C to stop${RESET}"
    echo ""

    # Check if port is available
    if command -v nc &>/dev/null; then
        if nc -z localhost "$port" 2>/dev/null; then
            log_warn "Port $port is already in use"
            echo "Trying to find available port..."
        fi
    fi

    # Create HTML directory
    local html_dir="${PORTAL_DIR}/html"
    mkdir -p "$html_dir"

    # Start Python HTTP server if available, otherwise use netcat
    if command -v python3 &>/dev/null; then
        cd "$html_dir"
        python3 -m http.server "$port" --bind "$host" 2>&1
    elif command -v python &>/dev/null; then
        cd "$html_dir"
        python -m SimpleHTTPServer "$port" 2>&1
    else
        log_error "Python not found. Cannot start portal."
        log_info "Install Python or use 'shipctl status' instead."
        return 1
    fi
}

#------------------------------------------------------------------------------
# Generate static HTML files
#------------------------------------------------------------------------------
portal_generate_static() {
    local html_dir="${PORTAL_DIR}/html"
    mkdir -p "$html_dir"

    # Generate index
    portal_dashboard > "${html_dir}/index.html"

    # Generate catalog
    portal_catalog > "${html_dir}/catalog.html"

    # Generate history
    portal_history > "${html_dir}/history.html"

    # Generate services
    portal_services > "${html_dir}/services.html"

    # Generate doctor page
    portal_generate_html "Doctor" '        <div class="card">
            <h2>🔍 Environment Doctor</h2>
            <pre>Run <code>shipctl doctor</code> in terminal for full diagnostics.</pre>
        </div>' > "${html_dir}/doctor.html"

    # Generate diff page
    portal_generate_html "Drift Detection" '        <div class="card">
            <h2>📊 Drift Detection</h2>
            <pre>Run <code>shipctl gitops diff</code> in terminal to check for drift.</pre>
        </div>' > "${html_dir}/diff.html"

    log_success "Static HTML generated in ${html_dir}"
}

#------------------------------------------------------------------------------
# Open portal in browser
#------------------------------------------------------------------------------
portal_open() {
    local url="http://${PORTAL_HOST}:${PORTAL_PORT}"

    if command -v open &>/dev/null; then
        open "$url"
    elif command -v xdg-open &>/dev/null; then
        xdg-open "$url"
    elif command -v start &>/dev/null; then
        start "$url"
    else
        echo "Open this URL in your browser: $url"
    fi
}
