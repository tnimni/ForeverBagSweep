#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADDON_NAME="ForeverBagSweep"
WOW_ADDONS_DIR="${WOW_ADDONS_DIR:-/Applications/World of Warcraft/_forever_/Interface/AddOns}"
TARGET_DIR="${WOW_ADDONS_DIR}/${ADDON_NAME}"
BACKUP_DIR="${SCRIPT_DIR}/.backup/${ADDON_NAME}"
TMP_DIR=""

cleanup() {
    if [[ -n "${TMP_DIR:-}" && -d "$TMP_DIR" ]]; then
        rm -rf "$TMP_DIR"
    fi
}
trap cleanup EXIT

print_usage() {
    cat <<EOF
ForeverBagSweep Installer (macOS)

Usage:
  ./install.sh              Install latest ForeverBagSweep from 'main' (backs up existing install)
  ./install.sh previous     Replace installed addon with the previous version (v1.7.0 / backup)
  ./install.sh revert       Alias for 'previous'
  ./install.sh status       Show currently installed addon version

Environment:
  WOW_ADDONS_DIR            Override WoW Forever AddOns path
                            (default: /Applications/World of Warcraft/_forever_/Interface/AddOns)
EOF
}

get_toc_version() {
    local toc_file="$1"
    if [[ -f "$toc_file" ]]; then
        grep -E '^## Version:' "$toc_file" | head -n 1 | sed 's/^## Version:[[:space:]]*//'
    else
        echo "not installed"
    fi
}

backup_existing() {
    if [[ -d "$TARGET_DIR" ]]; then
        mkdir -p "$(dirname "$BACKUP_DIR")"
        rm -rf "$BACKUP_DIR"
        cp -R "$TARGET_DIR" "$BACKUP_DIR"
        echo "Backed up existing installation ($(get_toc_version "$BACKUP_DIR/${ADDON_NAME}.toc")) to .backup/${ADDON_NAME}"
    fi
}

install_from_dir() {
    local src_dir="$1"
    if [[ ! -d "$WOW_ADDONS_DIR" ]]; then
        echo "Error: WoW Forever AddOns directory not found at:"
        echo "  $WOW_ADDONS_DIR"
        echo "Set WOW_ADDONS_DIR=/path/to/_forever_/Interface/AddOns and try again."
        exit 1
    fi
    if [[ ! -f "$src_dir/${ADDON_NAME}.toc" ]]; then
        echo "Error: ${ADDON_NAME}.toc not found in $src_dir"
        exit 1
    fi

    rm -rf "$TARGET_DIR"
    cp -R "$src_dir" "$TARGET_DIR"
    echo "Installed ${ADDON_NAME} $(get_toc_version "$TARGET_DIR/${ADDON_NAME}.toc") -> $TARGET_DIR"
    echo "Run /reload in-game (or restart WoW Forever if new files were added)."
}

install_from_branch() {
    local branch="$1"
    if ! git -C "$SCRIPT_DIR" rev-parse --verify "$branch" >/dev/null 2>&1; then
        echo "Error: git branch '$branch' not found."
        exit 1
    fi
    TMP_DIR="$(mktemp -d)"
    git -C "$SCRIPT_DIR" archive "$branch" "$ADDON_NAME" | tar -x -C "$TMP_DIR"
    install_from_dir "$TMP_DIR/$ADDON_NAME"
}

CMD="${1:-install}"

case "$CMD" in
    install|main)
        backup_existing
        if git -C "$SCRIPT_DIR" rev-parse --verify "main" >/dev/null 2>&1; then
            install_from_branch "main"
        else
            install_from_dir "${SCRIPT_DIR}/${ADDON_NAME}"
        fi
        ;;
    local)
        backup_existing
        install_from_dir "${SCRIPT_DIR}/${ADDON_NAME}"
        ;;
    previous|revert)
        if [[ -d "$BACKUP_DIR" ]]; then
            echo "Restoring previous version from local backup..."
            install_from_dir "$BACKUP_DIR"
        elif git -C "$SCRIPT_DIR" rev-parse --verify "v1.7.0" >/dev/null 2>&1; then
            echo "Restoring previous version from tag 'v1.7.0'..."
            install_from_branch "v1.7.0"
        else
            echo "Error: Neither local backup (.backup/${ADDON_NAME}) nor tag 'v1.7.0' was found."
            exit 1
        fi
        ;;
    status)
        echo "Installed version: $(get_toc_version "$TARGET_DIR/${ADDON_NAME}.toc")"
        echo "Target path:       $TARGET_DIR"
        if [[ -d "$BACKUP_DIR" ]]; then
            echo "Saved backup:      $(get_toc_version "$BACKUP_DIR/${ADDON_NAME}.toc")"
        fi
        ;;
    -h|--help|help)
        print_usage
        ;;
    *)
        echo "Unknown command: $CMD"
        echo ""
        print_usage
        exit 1
        ;;
esac
