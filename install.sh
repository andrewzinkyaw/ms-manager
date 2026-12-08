#!/bin/bash
# MS Manager — installer
# Installs ms-manager.sh as `menu` and `msmanager`, then runs first-time setup.
# Repo: andrewzinkyaw/ms-manager (override: MS_MANAGER_REPO)
#   bash <(curl -Ls https://raw.githubusercontent.com/andrewzinkyaw/ms-manager/main/install.sh)
set -u

REPO="${MS_MANAGER_REPO:-andrewzinkyaw/ms-manager}"
BRANCH="${MS_MANAGER_BRANCH:-main}"
BASE="https://raw.githubusercontent.com/$REPO/$BRANCH"
MENU_BIN="${MENU_BIN:-/usr/local/bin/menu}"

fail() { echo "❌ $*" >&2; exit 1; }
info() { echo "ℹ️ $*"; }

[[ $EUID -eq 0 ]] || fail "Run as root (sudo -i first)."

for cmd in curl; do
    command -v "$cmd" >/dev/null 2>&1 || {
        info "Installing missing tool: $cmd"
        apt-get update -qq >/dev/null 2>&1 || true
        apt-get install -y -qq "$cmd" >/dev/null 2>&1 || fail "Cannot install $cmd."
    }
done

TMP_DIR="$(mktemp -d)" || fail "Cannot create temp dir."
trap 'rm -rf "$TMP_DIR"' EXIT

info "Downloading MS Manager v1.1.0 from $REPO..."
curl -fLsS -o "$TMP_DIR/ms-manager.sh" "$BASE/ms-manager.sh" \
    || fail "Download failed: $BASE/ms-manager.sh — is the repo + file public yet?"
bash -n "$TMP_DIR/ms-manager.sh" || fail "Downloaded script failed syntax check. Aborting."
chmod +x "$TMP_DIR/ms-manager.sh"

info "Installing to $MENU_BIN ..."
install -m 0755 "$TMP_DIR/ms-manager.sh" "$MENU_BIN" || fail "Cannot install to $MENU_BIN."
ln -sf "$MENU_BIN" /usr/local/bin/msmanager 2>/dev/null || true
[[ -x "$MENU_BIN" ]] || fail "Install finished but $MENU_BIN is missing."

if [[ "${MS_SETUP:-1}" == "0" ]]; then
    info "MS_SETUP=0 — skipping first-time setup (test mode)."
else
    "$MENU_BIN" --install-setup || fail "First-time setup failed."
fi

echo "✅ MS Manager installed."
echo "Run: menu"
printf '\033[1;36mMS Manager — Support: t.me/andrew_ms_7\033[0m\n'
