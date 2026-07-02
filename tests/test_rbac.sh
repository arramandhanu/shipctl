#!/usr/bin/env bash
#==============================================================================
# Behavioral Tests - rbac.sh
#==============================================================================

TEST_DIR_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$TEST_DIR_PATH")"

# Set test environment BEFORE sourcing
export SHIPCTL_RBAC_DIR="/tmp/shipctl-test-rbac-$$"
TEST_RBAC_DIR="$SHIPCTL_RBAC_DIR"
rm -rf "$TEST_RBAC_DIR"

source "${TEST_DIR_PATH}/helpers/mock.sh"
source "${PROJECT_ROOT}/lib/colors.sh"
source "${PROJECT_ROOT}/lib/rbac.sh"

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
echo -e "\033[0;36m━━━ Behavioral Tests: rbac.sh ━━━\033[0m"
echo ""

# Test rbac_init
echo -e "\033[0;36m[TEST] rbac_init\033[0m"

rbac_init

if [[ -d "$TEST_RBAC_DIR" ]]; then log_pass "rbac_init: creates directory"
else log_fail "rbac_init: should create directory"; fi

RBAC_ROLES_FILE=$(rbac_get_roles_file)
if [[ -f "$RBAC_ROLES_FILE" ]]; then log_pass "rbac_init: creates roles file"
else log_fail "rbac_init: should create roles file"; fi

RBAC_USERS_FILE=$(rbac_get_users_file)
if [[ -f "$RBAC_USERS_FILE" ]]; then log_pass "rbac_init: creates users file"
else log_fail "rbac_init: should create users file"; fi

# Test rbac_current_user
echo ""
echo -e "\033[0;36m[TEST] rbac_current_user\033[0m"

user=$(rbac_current_user)
if [[ -n "$user" ]]; then log_pass "rbac_current_user: returns user"
else log_fail "rbac_current_user: should return user"; fi

# Test rbac_get_role_permissions
echo ""
echo -e "\033[0;36m[TEST] rbac_get_role_permissions\033[0m"

perms=$(rbac_get_role_permissions "admin")
if [[ "$perms" == *"deploy:all"* ]]; then log_pass "rbac_get_role_permissions: admin has deploy:all"
else log_fail "rbac_get_role_permissions: admin should have deploy:all"; fi

perms=$(rbac_get_role_permissions "viewer")
if [[ "$perms" == *"catalog:read"* ]]; then log_pass "rbac_get_role_permissions: viewer has catalog:read"
else log_fail "rbac_get_role_permissions: viewer should have catalog:read"; fi

# Test rbac_has_permission (admin role grants permission)
echo ""
echo -e "\033[0;36m[TEST] rbac_has_permission\033[0m"

# Add a user with admin role and test their permission
rbac_add_user "adminuser" "admin"

if rbac_has_permission "adminuser" "deploy:all"; then log_pass "rbac_has_permission: admin role grants deploy:all"
else log_fail "rbac_has_permission: admin should grant deploy:all"; fi

# Test rbac_add_user
echo ""
echo -e "\033[0;36m[TEST] rbac_add_user\033[0m"

rbac_add_user "testuser" "deployer"

RBAC_USERS_FILE=$(rbac_get_users_file)
if grep -q "testuser" "$RBAC_USERS_FILE" 2>/dev/null; then log_pass "rbac_add_user: adds user"
else log_fail "rbac_add_user: should add user"; fi

# Test rbac_list_users
echo ""
echo -e "\033[0;36m[TEST] rbac_list_users\033[0m"

output=$(rbac_list_users 2>&1)
if [[ "$output" == *"testuser"* ]]; then log_pass "rbac_list_users: shows added user"
else log_fail "rbac_list_users: should show added user"; fi

# Test rbac_audit
echo ""
echo -e "\033[0;36m[TEST] rbac_audit\033[0m"

rbac_audit "TEST_ACTION" "testuser" "test_resource" "success" "test details"

RBAC_AUDIT_FILE=$(rbac_get_audit_file)
if [[ -f "$RBAC_AUDIT_FILE" ]]; then log_pass "rbac_audit: creates audit log"
else log_fail "rbac_audit: should create audit log"; fi

# Test rbac_show_audit
echo ""
echo -e "\033[0;36m[TEST] rbac_show_audit\033[0m"

output=$(rbac_show_audit 5 2>&1)
if [[ "$output" == *"TEST_ACTION"* ]]; then log_pass "rbac_show_audit: shows audit entries"
else log_fail "rbac_show_audit: should show audit entries"; fi

# Cleanup
rm -rf "$TEST_RBAC_DIR"

# Summary
echo ""
echo -e "\033[0;36m━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m"
echo -e "  Passed: \033[0;32m${TESTS_PASSED}\033[0m"
echo -e "  Failed: \033[0;31m${TESTS_FAILED}\033[0m"
echo -e "\033[0;36m━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m"

[[ $TESTS_FAILED -gt 0 ]] && exit 1 || exit 0
