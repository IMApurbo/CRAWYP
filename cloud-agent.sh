#!/bin/bash
#
# CRAWYP - cloud-agent.sh
# OpenCode runs HERE (cloud) and works on your PC over SSH, reached through
# whichever tunnel provider you started with start-ssh.sh (Cloudflare Quick
# Tunnel, ngrok, Serveo, or localhost.run). Uses the OpenCode terminal
# interface.

set -e

info()  { echo "[*] $1"; }
warn()  { echo "[!] $1"; }
error() { echo "[ERROR] $1" >&2; }

SUDO=""
[ "$(id -u)" -ne 0 ] && SUDO="sudo"

echo "Which tunnel provider did you start with start-ssh.sh?"
echo "  1. Cloudflare Quick Tunnel - hostname ends in .trycloudflare.com"
echo "  2. ngrok                   - host:port it printed, e.g. 0.tcp.ngrok.io:12345"
echo "  3. Serveo                  - port it printed on serveo.net"
echo "  4. localhost.run           - port it printed on localhost.run"
read -rp "> Choose [1-4]: " PROVIDER
echo

SSH_USER=""
SSH_HOST=""
SSH_PORT=""
EXTRA_SSH_OPTS=()

case "$PROVIDER" in
    1)
        read -rp "> Tunnel hostname from start-ssh.sh (xxxx.trycloudflare.com): " SSH_HOST
        SSH_HOST="${SSH_HOST#https://}"
        SSH_HOST="${SSH_HOST%/}"
        read -rp "> SSH username on your device: " SSH_USER
        [ -n "$SSH_HOST" ] && [ -n "$SSH_USER" ] || { error "Hostname and username are required."; exit 1; }

        if ! command -v cloudflared >/dev/null 2>&1; then
            info "Installing cloudflared..."
            case "$(uname -m)" in
                x86_64) ARCH=amd64 ;;
                aarch64) ARCH=arm64 ;;
                *) error "Unsupported architecture"; exit 1 ;;
            esac
            $SUDO curl -fsSL -o /usr/local/bin/cloudflared \
                "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-${ARCH}"
            $SUDO chmod +x /usr/local/bin/cloudflared
        fi
        EXTRA_SSH_OPTS=(-o "ProxyCommand=$(command -v cloudflared) access ssh --hostname %h")

        info "Waiting for $SSH_HOST to resolve..."
        for _ in $(seq 1 12); do
            getent hosts "$SSH_HOST" >/dev/null && break
            sleep 5
        done
        if ! getent hosts "$SSH_HOST" >/dev/null; then
            IP=$(curl -fsS -H 'accept: application/dns-json' \
                "https://cloudflare-dns.com/dns-query?name=${SSH_HOST}&type=A" |
                grep -oE '"data":"[0-9.]+"' | head -n1 | cut -d'"' -f4 || true)
            [ -n "$IP" ] || { error "Hostname does not exist. Is start-ssh.sh still running? Check the spelling."; exit 1; }
            info "Local DNS can't see it; adding $IP to /etc/hosts."
            echo "$IP $SSH_HOST" | $SUDO tee -a /etc/hosts >/dev/null
        fi
        ;;
    2)
        read -rp "> ngrok address from start-ssh.sh (host:port, e.g. 0.tcp.ngrok.io:12345): " NG_ADDR
        SSH_HOST="${NG_ADDR%%:*}"
        SSH_PORT="${NG_ADDR##*:}"
        read -rp "> SSH username on your device: " SSH_USER
        [ -n "$SSH_HOST" ] && [ -n "$SSH_PORT" ] && [ -n "$SSH_USER" ] || { error "Host, port and username are required."; exit 1; }
        ;;
    3)
        read -rp "> Serveo port from start-ssh.sh: " SSH_PORT
        SSH_HOST="serveo.net"
        read -rp "> SSH username on your device: " SSH_USER
        [ -n "$SSH_PORT" ] && [ -n "$SSH_USER" ] || { error "Port and username are required."; exit 1; }
        ;;
    4)
        read -rp "> localhost.run port from start-ssh.sh: " SSH_PORT
        SSH_HOST="localhost.run"
        read -rp "> SSH username on your device: " SSH_USER
        [ -n "$SSH_PORT" ] && [ -n "$SSH_USER" ] || { error "Port and username are required."; exit 1; }
        ;;
    *)
        error "Invalid choice."
        exit 1
        ;;
esac

[ -n "$SSH_PORT" ] && EXTRA_SSH_OPTS+=(-p "$SSH_PORT")

# ---- OpenCode via npm ----
if ! command -v npm >/dev/null 2>&1; then
    info "Installing Node.js and npm..."
    $SUDO apt-get update -qq || true
    $SUDO apt-get install -y -qq nodejs npm
fi
if ! command -v opencode >/dev/null 2>&1; then
    info "Installing OpenCode with npm..."
    if [ -w "$(npm prefix -g)/lib" ]; then
        npm install -g --allow-scripts=opencode-ai opencode-ai
    else
        $SUDO npm install -g --allow-scripts=opencode-ai opencode-ai
    fi
fi

# ---- SSH to your PC ----
info "Setting up SSH to your PC..."
mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
KEY="$HOME/.ssh/crawyp_ed25519"
[ -f "$KEY" ] || ssh-keygen -q -t ed25519 -N "" -C crawyp-cloud -f "$KEY"
touch "$HOME/.ssh/config"
sed -i "/# >>> CRAWYP START/,/# <<< CRAWYP END/d" "$HOME/.ssh/config"

{
    echo "# >>> CRAWYP START"
    echo "Host crawyp"
    echo "    HostName ${SSH_HOST}"
    echo "    User ${SSH_USER}"
    echo "    IdentityFile ${KEY}"
    [ -n "$SSH_PORT" ] && echo "    Port ${SSH_PORT}"
    if [ "$PROVIDER" = "1" ]; then
        echo "    ProxyCommand $(command -v cloudflared) access ssh --hostname %h"
    fi
    echo "    StrictHostKeyChecking accept-new"
    echo "    ServerAliveInterval 30"
    echo "# <<< CRAWYP END"
} >> "$HOME/.ssh/config"
chmod 600 "$HOME/.ssh/config"

if ! ssh -o BatchMode=yes crawyp true 2>/dev/null; then
    info "Enter your PC password once to install the SSH key."
    ssh-copy-id -i "${KEY}.pub" crawyp
fi
ssh -o BatchMode=yes crawyp true || { error "SSH to your PC failed."; exit 1; }
info "PC connected."

# ---- Tell the agent where to work ----
WORK="$HOME/crawyp-workspace"
mkdir -p "$WORK" && cd "$WORK"
cat > AGENTS.md <<'EOF'
# Remote machine
The user's PC is reachable with `ssh crawyp`. You are running on a cloud
machine. Unless the user says otherwise, do all work on the PC:
run commands as `ssh crawyp '<command>'` and copy files with `scp`.
Do not edit local files as a substitute for files on the PC.
Ask before deleting anything or changing system settings.
EOF

# ---- Global agent instructions for OpenCode ----
AGENTS_URL="https://raw.githubusercontent.com/IMApurbo/CRAWYP/main/AGENTS.md"
AGENTS_FILE="$HOME/.config/opencode/AGENTS.md"
info "Downloading AGENTS.md..."
mkdir -p "$(dirname "$AGENTS_FILE")"
# Download to a temp file first, so a failed download keeps the old copy.
if curl -fsSL "$AGENTS_URL" -o "$AGENTS_FILE.tmp"; then
    mv "$AGENTS_FILE.tmp" "$AGENTS_FILE"
    info "Saved to $AGENTS_FILE"
else
    rm -f "$AGENTS_FILE.tmp"
    error "Could not download AGENTS.md, continuing without the update."
fi

# ---- Start OpenCode CLI ----
info "Starting OpenCode..."
exec opencode
