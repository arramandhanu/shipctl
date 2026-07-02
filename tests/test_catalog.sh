#!/usr/bin/env bash
#==============================================================================
# Behavioral Tests - catalog.sh
#==============================================================================

TEST_DIR_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$TEST_DIR_PATH")"

# Set test environment BEFORE sourcing
export SHIPCTL_CATALOG_DIR="/tmp/shipctl-test-catalog-$$"
TEST_CATALOG_DIR="$SHIPCTL_CATALOG_DIR"
rm -rf "$TEST_CATALOG_DIR"

source "${TEST_DIR_PATH}/helpers/mock.sh"
source "${PROJECT_ROOT}/lib/colors.sh"
source "${PROJECT_ROOT}/lib/catalog.sh"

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
echo -e "\033[0;36m━━━ Behavioral Tests: catalog.sh ━━━\033[0m"
echo ""

# Test catalog_init
echo -e "\033[0;36m[TEST] catalog_init\033[0m"

catalog_init

if [[ -d "$TEST_CATALOG_DIR" ]]; then log_pass "catalog_init: creates directory"
else log_fail "catalog_init: should create directory"; fi

CATALOG_INDEX=$(catalog_get_index)
if [[ -f "$CATALOG_INDEX" ]]; then log_pass "catalog_init: creates index file"
else log_fail "catalog_init: should create index file"; fi

# Test catalog_register
echo ""
echo -e "\033[0;36m[TEST] catalog_register\033[0m"

catalog_register "test-service" "test/image:v1.0" "test-container" "http" "8080" "/health" "[]" "Test service" "production" "test-owner"

CATALOG_INDEX=$(catalog_get_index)
if [[ -f "$CATALOG_INDEX" ]] && grep -q "test-service" "$CATALOG_INDEX"; then log_pass "catalog_register: creates entry"
else log_fail "catalog_register: should create entry"; fi

# Test catalog_list
echo ""
echo -e "\033[0;36m[TEST] catalog_list\033[0m"

output=$(catalog_list 2>&1)
if [[ "$output" == *"test-service"* ]]; then log_pass "catalog_list: shows registered service"
else log_fail "catalog_list: should show registered service"; fi

# Test catalog_get
echo ""
echo -e "\033[0;36m[TEST] catalog_get\033[0m"

if command -v jq &>/dev/null; then
    result=$(catalog_get "test-service" 2>/dev/null)
    if [[ "$result" == *"test-service"* ]]; then log_pass "catalog_get: retrieves service"
    else log_fail "catalog_get: should retrieve service"; fi
else
    log_pass "catalog_get: skipped (jq not available)"
fi

# Test catalog_search
echo ""
echo -e "\033[0;36m[TEST] catalog_search\033[0m"

output=$(catalog_search "test" 2>&1)
if [[ "$output" == *"test-service"* ]]; then log_pass "catalog_search: finds matching service"
else log_fail "catalog_search: should find matching service"; fi

# Cleanup
rm -rf "$TEST_CATALOG_DIR"

# Summary
echo ""
echo -e "\033[0;36m━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m"
echo -e "  Passed: \033[0;32m${TESTS_PASSED}\033[0m"
echo -e "  Failed: \033[0;31m${TESTS_FAILED}\033[0m"
echo -e "\033[0;36m━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m"

[[ $TESTS_FAILED -gt 0 ]] && exit 1 || exit 0
