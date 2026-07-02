#!/usr/bin/env bash
#==============================================================================
# Behavioral Tests - gitops.sh
#==============================================================================

TEST_DIR_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$TEST_DIR_PATH")"

source "${TEST_DIR_PATH}/helpers/mock.sh"
source "${PROJECT_ROOT}/lib/colors.sh"
source "${PROJECT_ROOT}/lib/gitops.sh"

TESTS_PASSED=0
TESTS_FAILED=0

log_pass() { echo -e "  \033[0;32m✓\033[0m $1"; ((TESTS_PASSED++)) || true; }
log_fail() { echo -e "  \033[0;31m✗\033[0m $1"; ((TESTS_FAILED++)) || true; }

assert_eq() {
    local expected="$1" actual="$2" msg="${3:-assertion}"
    if [[ "$expected" == "$actual" ]]; then log_pass "$msg"
    else log_fail "$msg (expected: '$expected', got: '$actual')"; fi
}

echo ""
echo -e "\033[0;36m━━━ Behavioral Tests: gitops.sh ━━━\033[0m"
echo ""

# Test gitops_init
echo -e "\033[0;36m[TEST] gitops_init\033[0m"

export SHIPCTL_GITOPS_DIR="/tmp/shipctl-test-gitops-$$"
GITOPS_DIR="$SHIPCTL_GITOPS_DIR"
rm -rf "$GITOPS_DIR"

gitops_init

if [[ -d "$GITOPS_DIR" ]]; then log_pass "gitops_init: creates directory"
else log_fail "gitops_init: should create directory"; fi

if [[ -d "$GITOPS_HISTORY_DIR" ]]; then log_pass "gitops_init: creates history directory"
else log_fail "gitops_init: should create history directory"; fi

# Test gitops_detect_drift (without config)
echo ""
echo -e "\033[0;36m[TEST] gitops_detect_drift\033[0m"

# Create a mock desired state
cat > "${GITOPS_DIR}/desired.yaml" <<'EOF'
apiVersion: shipctl.io/v1
kind: DesiredState
spec:
  services:
    - name: test-service
      image: test/image:v1.0
EOF

output=$(gitops_detect_drift 2>&1)
if [[ -f "$GITOPS_DRIFT_FILE" ]]; then log_pass "gitops_detect_drift: generates drift report"
else log_fail "gitops_detect_drift: should generate drift report"; fi

# Test gitops_diff
echo ""
echo -e "\033[0;36m[TEST] gitops_diff\033[0m"

output=$(gitops_diff 2>&1)
if [[ "$output" == *"Desired State"* ]]; then log_pass "gitops_diff: shows desired state"
else log_fail "gitops_diff: should show desired state"; fi

if [[ "$output" == *"Actual State"* ]]; then log_pass "gitops_diff: shows actual state"
else log_fail "gitops_diff: should show actual state"; fi

# Cleanup
rm -rf "$SHIPCTL_GITOPS_DIR"

# Summary
echo ""
echo -e "\033[0;36m━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m"
echo -e "  Passed: \033[0;32m${TESTS_PASSED}\033[0m"
echo -e "  Failed: \033[0;31m${TESTS_FAILED}\033[0m"
echo -e "\033[0;36m━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m"

[[ $TESTS_FAILED -gt 0 ]] && exit 1 || exit 0
