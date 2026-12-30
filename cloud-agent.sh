#!/bin/bash
#
# CRAWYP - cloud-agent.sh
# Connect Remote Agent With Your PC
# Developed by IMApurbo
#
# Runs in a cloud shell / cloud VM. Connects through the CRAWYP tunnel
# created by start-ssh.py on your device, installs OpenCode on that
# device over SSH, and launches its web UI there -- forwarded back to
# this cloud machine so you can drive it from a browser.

set -e

CYAN='\033[96m'; GREEN='\033[92m'; YELLOW='\033[93m'; RED='\033[91m'; DIM='\033[2m'; BOLD='\033[1m'; RESET='\033[0m'

banner() {
cat <<'EOF'
   ██████ ██████   █████  ██     ██ ██    ██ ██████
  ██      ██   ██ ██   ██ ██     ██  ██  ██  ██   ██
  ██      ██████  ███████ ██  █  ██   ████   ██████
  ██      ██   ██ ██   ██ ██ ███ ██    ██    ██
   ██████ ██   ██ ██   ██  ███ ███     ██    ██
EOF
echo -e "${DIM}  Connect Remote Agent With Your PC${RESET}"
echo -e "${DIM}  Developed by IMApurbo${RESET}"
echo
}

info()  { echo -e "${CYAN}[*]${RESET} $1"; }
ok()    { echo -e "${GREEN}[OK]${RESET} $1"; }
warn()  { echo -e "${YELLOW}[!]${RESET} $1"; }
error() { echo -e "${RED}[ERROR]${RESET} $1"; }

banner

# --------------------------------------------------------------------
# 1. Gather info
# --------------------------------------------------------------------
read -rp "$(echo -e "${BOLD}>${RESET} Tunnel hostname from start-ssh.py (e.g. xxxx.trycloudflare.com): ")" TUNNEL_HOST
read -rp "$(echo -e "${BOLD}>${RESET} SSH username on your device: ")" SSH_USER
read -rp "$(echo -e "${BOLD}>${RESET} Local port for OpenCode's web UI [4096]: ")" LOCAL_PORT
LOCAL_PORT="${LOCAL_PORT:-4096}"
read -rp "$(echo -e "${BOLD}>${RESET} Set a password to protect the OpenCode web UI? (leave blank for none): ")" OC_PASSWORD

if [[ -z "$TUNNEL_HOST" || -z "$SSH_USER" ]]; then
    error "Hostname and SSH username are required."
    exit 1
fi

HOST_ALIAS="crawyp"

# --------------------------------------------------------------------
# 2. Install cloudflared on this (cloud) machine
# --------------------------------------------------------------------
info "Installing cloudflared on this cloud machine..."
if ! command -v cloudflared &>/dev/null; then
    if command -v apt-get &>/dev/null; then
        sudo apt-get update -qq 2>/dev/null || true
        ARCH=$(dpkg --print-architecture 2>/dev/null || echo amd64)
    else
        ARCH="amd64"
    fi
    case "$ARCH" in
        arm64) PKG_ARCH="arm64" ;;
        armhf) PKG_ARCH="arm" ;;
        *) PKG_ARCH="amd64" ;;
    esac

    if sudo -n true 2>/dev/null && command -v dpkg &>/dev/null; then
        TMP_DEB="/tmp/cloudflared-linux-${PKG_ARCH}.deb"
        curl -fsSL -o "$TMP_DEB" "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-${PKG_ARCH}.deb"
        sudo dpkg -i "$TMP_DEB" || sudo apt-get -f install -y -qq
        rm -f "$TMP_DEB"
    else
        mkdir -p "$HOME/.local/bin"
        curl -fsSL -o "$HOME/.local/bin/cloudflared" \
            "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-${PKG_ARCH}"
        chmod +x "$HOME/.local/bin/cloudflared"
        export PATH="$HOME/.local/bin:$PATH"
    fi
    ok "cloudflared installed."
else
    ok "cloudflared already installed."
fi

# --------------------------------------------------------------------
# 3. Wire up SSH through the tunnel
# --------------------------------------------------------------------
info "Configuring SSH access through the CRAWYP tunnel..."
mkdir -p "$HOME/.ssh"
chmod 700 "$HOME/.ssh"
SSH_CONFIG="$HOME/.ssh/config"

# Remove any previous CRAWYP block, then append a fresh one
if [ -f "$SSH_CONFIG" ]; then
    sed -i "/# >>> CRAWYP START/,/# <<< CRAWYP END/d" "$SSH_CONFIG"
fi

CLOUDFLARED_BIN=$(command -v cloudflared || echo "$HOME/.local/bin/cloudflared")

cat >> "$SSH_CONFIG" <<EOF
# >>> CRAWYP START
Host ${HOST_ALIAS}
    HostName localhost
    User ${SSH_USER}
    Port 22
    ProxyCommand ${CLOUDFLARED_BIN} access ssh --hostname ${TUNNEL_HOST}
    StrictHostKeyChecking accept-new
    ServerAliveInterval 30
# <<< CRAWYP END
EOF
chmod 600 "$SSH_CONFIG"
ok "SSH alias '${HOST_ALIAS}' configured."

# --------------------------------------------------------------------
# 4. Test the connection
# --------------------------------------------------------------------
info "Testing connection to your device (you'll be asked for its password)..."
if ! ssh "${HOST_ALIAS}" "echo connected"; then
    error "Could not reach your device. Double-check the hostname and that start-ssh.py is still running there."
    exit 1
fi
ok "Device reachable."

# --------------------------------------------------------------------
# 5. Install OpenCode on the device (if missing) and launch it there
# --------------------------------------------------------------------
info "Checking for OpenCode on your device..."
ssh "${HOST_ALIAS}" 'export PATH="$HOME/.opencode/bin:$PATH"; command -v opencode >/dev/null 2>&1 || curl -fsSL https://opencode.ai/install | bash'
ok "OpenCode is installed on your device."

info "Starting OpenCode's web UI on your device and forwarding it here..."
PASS_ENV=""
if [ -n "$OC_PASSWORD" ]; then
    PASS_ENV="OPENCODE_SERVER_PASSWORD='${OC_PASSWORD}'"
fi

echo
warn "Keep this terminal open — closing it stops the forwarded session."
echo

# -L forwards this cloud machine's LOCAL_PORT to the device's LOCAL_PORT,
# tunneled over the same SSH connection that goes through cloudflared.
ssh -L "${LOCAL_PORT}:127.0.0.1:${LOCAL_PORT}" "${HOST_ALIAS}" \
    "export PATH=\"\$HOME/.opencode/bin:\$PATH\"; ${PASS_ENV} opencode serve --hostname 127.0.0.1 --port ${LOCAL_PORT}" &
SSH_PID=$!

sleep 3

echo -e "${GREEN}${BOLD}============================================================${RESET}"
echo -e "${GREEN}${BOLD} Everything is set up!${RESET}"
echo -e "${GREEN}${BOLD}============================================================${RESET}"
echo -e "  SSH into your device anytime with:   ${BOLD}ssh ${HOST_ALIAS}${RESET}"
echo -e "  OpenCode web UI:                     ${BOLD}http://localhost:${LOCAL_PORT}${RESET}"
if [ -n "$OC_PASSWORD" ]; then
    echo -e "  Web UI username:                     opencode"
    echo -e "  Web UI password:                     (the one you just set)"
fi
echo
echo -e "  Open the URL above in this cloud shell's web preview / port"
echo -e "  forwarding panel to start using OpenCode, running on your"
echo -e "  own PC."
echo -e "${GREEN}${BOLD}============================================================${RESET}"

wait $SSH_PID
