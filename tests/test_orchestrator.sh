#!/usr/bin/env bash
#==============================================================================
# Behavioral Tests - orchestrator.sh
#
# Tests orchestrator dispatch behavior without invoking real Docker/Kubernetes.
#==============================================================================

TEST_DIR_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$TEST_DIR_PATH")"

source "${PROJECT_ROOT}/lib/colors.sh"
source "${PROJECT_ROOT}/lib/orchestrator.sh"

TESTS_PASSED=0
TESTS_FAILED=0

RED='\033[0;31m'
GREEN='\033[0;32m'
CYAN='\033[0;36m'
RESET='\033[0m'

log_pass() { echo -e "  ${GREEN}✓${RESET} $1"; ((TESTS_PASSED++)) || true; }
log_fail() { echo -e "  ${RED}✗${RESET} $1"; ((TESTS_FAILED++)) || true; }

assert_eq() {
    local expected="$1"
    local actual="$2"
    local msg="${3:-assertion}"

    if [[ "$expected" == "$actual" ]]; then
        log_pass "$msg"
    else
        log_fail "$msg (expected: '$expected', got: '$actual')"
    fi
}

compose_deploy_dry_run() { echo "compose:$*"; }
swarm_deploy_dry_run() { echo "swarm:$*"; }
k8s_deploy_dry_run() { echo "k8s:$*"; }

echo ""
echo -e "${CYAN}━━━ Behavioral Tests: orchestrator.sh ━━━${RESET}"
echo ""

echo -e "${CYAN}[TEST] orchestrator_deploy_dry_run${RESET}"

output=$(orchestrator_deploy_dry_run compose test/image v1 frontend compose.yml 2>/dev/null)
assert_eq "compose:test/image v1 frontend compose.yml" "$output" "compose dry-run dispatches correctly"

output=$(orchestrator_deploy_dry_run swarm test/image v1 frontend compose.yml shipctl 2>/dev/null)
assert_eq "swarm:test/image v1 frontend compose.yml shipctl" "$output" "swarm dry-run dispatches correctly"

output=$(orchestrator_deploy_dry_run kubernetes test/image v1 frontend deploy.yaml default 2>/dev/null)
assert_eq "k8s:test/image v1 frontend deploy.yaml default" "$output" "kubernetes dry-run dispatches correctly"

echo ""
echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
echo -e "  Passed: ${GREEN}${TESTS_PASSED}${RESET}"
echo -e "  Failed: ${RED}${TESTS_FAILED}${RESET}"
echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"

[[ $TESTS_FAILED -gt 0 ]] && exit 1 || exit 0
