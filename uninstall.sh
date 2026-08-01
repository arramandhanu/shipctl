#!/usr/bin/env bash
#==============================================================================
# shipctl - Uninstall Script
#
# Removes shipctl from system-wide or user installation.
#
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/arramandhanu/shipctl/main/uninstall.sh | bash
#   ./uninstall.sh
#
#==============================================================================
set -euo pipefail

REPO="arramandhanu/shipctl"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
RESET='\033[0m'

log_info() { echo -e "${CYAN}ℹ${RESET} $1"; }
log_success() { echo -e "${GREEN}✓${RESET} $1"; }
log_warn() { echo -e "${YELLOW}⚠${RESET} $1"; }
log_error() { echo -e "${RED}✗${RESET} $1"; }

echo ""
echo -e "${BOLD}shipctl Uninstaller${RESET}"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# Determine if sudo is needed
USE_SUDO=""
if [[ -w /usr/local/bin ]] || [[ $EUID -eq 0 ]]; then
    if [[ /usr/local/bin == *"/bin"* ]] && [[ -f /usr/local/bin/shipctl || -L /usr/local/bin/shipctl ]]; then
        USE_SUDO=""
    elif [[ -w /usr/local/bin ]]; then
        USE_SUDO=""
    else
        USE_SUDO="sudo"
    fi
elif [[ -w "$HOME/.local/bin" ]] || [[ -w "$HOME/.local" ]]; then
    USE_SUDO=""
else
    if command -v sudo &>/dev/null; then
        USE_SUDO="sudo"
        log_info "Will use sudo for system-wide removal"
    else
        log_error "Cannot write to any installation directory. Try running as root."
        exit 1
    fi
fi

# Installation paths
USER_BIN_DIR="$HOME/.local/bin"
USER_SHARE_DIR="$HOME/.local/share/shipctl"
SYSTEM_BIN_DIR="/usr/local/bin"
SYSTEM_SHARE_DIR="/usr/local/share/shipctl"
SYSTEM_BIN_DIR_ALT="/usr/bin"
SYSTEM_SHARE_DIR_ALT="/usr/share/shipctl"

# Remove shipctl binary
remove_binary() {
    local bin_path="$1"
    local name=$(basename "$bin_path")

    if [[ -f "$bin_path" ]] || [[ -L "$bin_path" ]]; then
        log_info "Removing $bin_path..."
        $USE_SUDO rm -f "$bin_path"
        log_success "Removed $name"
        return 0
    fi
    return 1
}

# Remove directory
remove_dir() {
    local dir_path="$1"

    if [[ -d "$dir_path" ]]; then
        log_info "Removing $dir_path..."
        $USE_SUDO rm -rf "$dir_path"
        log_success "Removed $dir_path"
        return 0
    fi
    return 1
}

# Remove completions
remove_completions() {
    local removed=0

    # Bash completions
    for path in \
        "/etc/bash_completion.d/shipctl" \
        "$HOME/.local/share/bash-completion/completions/shipctl" \
        "/usr/local/share/bash-completion/completions/shipctl"
    do
        if [[ -f "$path" ]]; then
            log_info "Removing $path..."
            $USE_SUDO rm -f "$path"
            log_success "Removed bash completion"
            removed=1
        fi
    done

    # Zsh completions
    for path in \
        "/usr/local/share/zsh/site-functions/_shipctl" \
        "$HOME/.local/share/zsh/site-functions/_shipctl" \
        "/usr/share/zsh/site-functions/_shipctl"
    do
        if [[ -f "$path" ]]; then
            log_info "Removing $path..."
            $USE_SUDO rm -f "$path"
            log_success "Removed zsh completion"
            removed=1
        fi
    done

    [[ $removed -eq 0 ]] && log_info "No completions found to remove"
}

# Detect installation type and remove
echo -e "${BOLD}Detecting installation...${RESET}"
echo ""

removed=0

# Try system-wide first
if [[ -f "$SYSTEM_BIN_DIR/shipctl" ]] || [[ -L "$SYSTEM_BIN_DIR/shipctl" ]]; then
    log_info "System-wide installation detected (/usr/local/bin)"
    echo ""

    remove_binary "$SYSTEM_BIN_DIR/shipctl" && removed=1
    remove_dir "$SYSTEM_SHARE_DIR"
    remove_completions

elif [[ -f "$SYSTEM_BIN_DIR_ALT/shipctl" ]] || [[ -L "$SYSTEM_BIN_DIR_ALT/shipctl" ]]; then
    log_info "System-wide installation detected (/usr/bin)"
    echo ""

    remove_binary "$SYSTEM_BIN_DIR_ALT/shipctl" && removed=1
    remove_dir "$SYSTEM_SHARE_DIR_ALT"
    remove_completions

elif [[ -f "$USER_BIN_DIR/shipctl" ]] || [[ -L "$USER_BIN_DIR/shipctl" ]]; then
    log_info "User installation detected"
    echo ""

    # Check if it's a symlink to shipctl
    local target
    target=$(readlink "$USER_BIN_DIR/shipctl" 2>/dev/null || echo "")
    if [[ "$target" == *"/.local/share/shipctl"* ]] || [[ "$target" == *"/usr/local/share/shipctl"* ]]; then
        $USE_SUDO rm -f "$USER_BIN_DIR/shipctl" 2>/dev/null || rm -f "$USER_BIN_DIR/shipctl"
        log_success "Removed symlink"
        removed=1
    else
        remove_binary "$USER_BIN_DIR/shipctl" && removed=1
    fi

    remove_dir "$USER_SHARE_DIR"
    remove_completions
fi

# Check Homebrew installation (Linux)
if command -v brew &>/dev/null; then
    if brew list shipctl &>/dev/null 2>&1; then
        log_info "Homebrew installation detected"
        echo ""
        log_info "Run 'brew uninstall shipctl' to remove"
        removed=1
    fi
fi

echo ""

if [[ $removed -eq 0 ]]; then
    log_warn "shipctl not found in standard locations"
    echo ""
    echo "Checked:"
    echo "  - $SYSTEM_BIN_DIR/shipctl"
    echo "  - $USER_BIN_DIR/shipctl"
    echo "  - Homebrew (if installed)"
    echo ""
    echo "If installed elsewhere, remove manually:"
    echo "  - Binary: which shipctl"
    echo "  - App files: ~/.local/share/shipctl"
else
    echo ""
    log_success "Uninstallation complete!"
    echo ""

    # Check if PATH needs cleanup hint
    if [[ ":$PATH:" != *":$USER_BIN_DIR:"* ]] && [[ -f "$USER_BIN_DIR" ]]; then
        echo "Note: You may want to remove ~/.local/bin from PATH if empty:"
        echo "  sed -i 's|export PATH=\".$USER_BIN_DIR:\$PATH\"||' ~/.bashrc"
    fi
fi
