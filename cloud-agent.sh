#!/bin/bash
#
# CRAWYP - cloud-agent.sh
# OpenCode runs HERE (cloud), works on your PC over SSH, and its web UI
# is published through a Cloudflare quick tunnel.

set -e

info()  { echo "[*] $1"; }
error() { echo "[ERROR] $1" >&2; }

SUDO=""
[ "$(id -u)" -ne 0 ] && SUDO="sudo"

read -rp "> Tunnel hostname from start-ssh.sh (xxxx.trycloudflare.com): " TUNNEL_HOST
read -rp "> SSH username on your device: " SSH_USER
read -rp "> Local port for OpenCode's web UI [4096]: " PORT
PORT="${PORT:-4096}"
read -rsp "> Web UI password (blank = generate one): " PASS
echo
TUNNEL_HOST="${TUNNEL_HOST#https://}"
TUNNEL_HOST="${TUNNEL_HOST%/}"
[ -n "$TUNNEL_HOST" ] && [ -n "$SSH_USER" ] || { error "Hostname and username are required."; exit 1; }
[ -n "$PASS" ] || PASS=$(head -c 18 /dev/urandom | base64 | tr '+/' '-_')

# ---- cloudflared ----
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

# ---- Wait for the tunnel hostname to resolve ----
info "Waiting for $TUNNEL_HOST to resolve..."
for _ in $(seq 1 12); do
    getent hosts "$TUNNEL_HOST" >/dev/null && break
    sleep 5
done
if ! getent hosts "$TUNNEL_HOST" >/dev/null; then
    IP=$(curl -fsS -H 'accept: application/dns-json' \
        "https://cloudflare-dns.com/dns-query?name=${TUNNEL_HOST}&type=A" |
        grep -oE '"data":"[0-9.]+"' | head -n1 | cut -d'"' -f4 || true)
    [ -n "$IP" ] || { error "Hostname does not exist. Is start-ssh.sh still running? Check the spelling."; exit 1; }
    info "Local DNS can't see it; adding $IP to /etc/hosts."
    echo "$IP $TUNNEL_HOST" | $SUDO tee -a /etc/hosts >/dev/null
fi

# ---- SSH to your PC ----
info "Setting up SSH to your PC..."
mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
KEY="$HOME/.ssh/crawyp_ed25519"
[ -f "$KEY" ] || ssh-keygen -q -t ed25519 -N "" -C crawyp-cloud -f "$KEY"
touch "$HOME/.ssh/config"
sed -i "/# >>> CRAWYP START/,/# <<< CRAWYP END/d" "$HOME/.ssh/config"
cat >> "$HOME/.ssh/config" <<EOF
# >>> CRAWYP START
Host crawyp
    HostName ${TUNNEL_HOST}
    User ${SSH_USER}
    IdentityFile ${KEY}
    ProxyCommand $(command -v cloudflared) access ssh --hostname %h
    StrictHostKeyChecking accept-new
    ServerAliveInterval 30
# <<< CRAWYP END
EOF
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

# ---- Start web UI and tunnel ----
cleanup() { kill $OC_PID $CF_PID 2>/dev/null || true; }
trap cleanup EXIT
OC_PID=""; CF_PID=""

export OPENCODE_SERVER_PASSWORD="$PASS" OPENCODE_PASSWORD="$PASS"
info "Starting OpenCode..."
opencode serve --hostname 127.0.0.1 --port "$PORT" > opencode.log 2>&1 &
OC_PID=$!
for _ in $(seq 1 60); do
    grep -q "listening" opencode.log && break
    kill -0 $OC_PID 2>/dev/null || break
    sleep 1
done
grep -q "listening" opencode.log || { error "OpenCode did not start (is port $PORT busy?)"; cat opencode.log; exit 1; }

info "Opening Cloudflare tunnel..."
cloudflared tunnel --url "http://127.0.0.1:$PORT" > cloudflared.log 2>&1 &
CF_PID=$!
URL=""
for _ in $(seq 1 45); do
    URL=$(grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' cloudflared.log | grep -v '//api\.' | head -n1 || true)
    [ -n "$URL" ] && break
    sleep 1
done
[ -n "$URL" ] || { error "No tunnel URL."; cat cloudflared.log; exit 1; }

echo
echo "  Web UI   : $URL   (may take a minute to resolve)"
echo "  Username : opencode"
echo "  Password : $PASS"
echo "  Keep this terminal open. Ctrl+C stops both."
wait $CF_PID
