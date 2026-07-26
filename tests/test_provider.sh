#!/usr/bin/env bash
#==============================================================================
# Behavioral Tests - provider.sh
#
# Tests provider dispatch behavior without invoking real cloud CLIs.
#==============================================================================

TEST_DIR_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$TEST_DIR_PATH")"

source "${PROJECT_ROOT}/lib/colors.sh"
source "${PROJECT_ROOT}/lib/provider.sh"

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

aws_ecs_deploy() { echo "aws_deploy:$*"; }
gcp_cloudrun_deploy() { echo "gcp_deploy:$*"; }
azure_aci_deploy() { echo "azure_deploy:$*"; }
alibaba_eci_deploy() { echo "alibaba_deploy:$*"; }

aws_ecs_rollback() { echo "aws_rollback:$*"; }
gcp_cloudrun_rollback() { echo "gcp_rollback:$*"; }
azure_aci_rollback() { echo "azure_rollback:$*"; }
alibaba_eci_rollback() { echo "alibaba_rollback:$*"; }

echo ""
echo -e "${CYAN}━━━ Behavioral Tests: provider.sh ━━━${RESET}"
echo ""

echo -e "${CYAN}[TEST] provider_deploy${RESET}"

output=$(provider_deploy aws demo/image v1 api api-container prod-cluster 2>/dev/null)
assert_eq "aws_deploy:demo/image v1 api api-container prod-cluster" "$output" "aws deploy passes service and container target"

output=$(provider_deploy azure demo/image v1 api worker-container 2>/dev/null)
assert_eq "azure_deploy:demo/image v1 worker-container" "$output" "azure deploy uses container target name"

output=$(provider_deploy alibaba demo/image v1 api worker-container 2>/dev/null)
assert_eq "alibaba_deploy:demo/image v1 worker-container" "$output" "alibaba deploy uses container target name"

echo ""
echo -e "${CYAN}[TEST] provider_rollback${RESET}"

output=$(provider_rollback aws demo/image prev api api-container prod-cluster 2>/dev/null)
assert_eq "aws_rollback:api prod-cluster" "$output" "aws rollback keeps ECS service identity"

output=$(provider_rollback azure demo/image prev api worker-container 2>/dev/null)
assert_eq "azure_rollback:demo/image prev worker-container" "$output" "azure rollback uses container target name"

output=$(provider_rollback alibaba demo/image prev api worker-container 2>/dev/null)
assert_eq "alibaba_rollback:demo/image prev worker-container" "$output" "alibaba rollback uses container target name"

echo ""
echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
echo -e "  Passed: ${GREEN}${TESTS_PASSED}${RESET}"
echo -e "  Failed: ${RED}${TESTS_FAILED}${RESET}"
echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"

[[ $TESTS_FAILED -gt 0 ]] && exit 1 || exit 0
