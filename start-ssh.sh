#!/bin/bash
#
# CRAWYP - start-ssh.sh
# Connect Remote Agent With Your PC
# Developed by IMApurbo
#
# Sets up OpenSSH (simple password login) on this device and exposes it
# through a tunnel (Cloudflare Quick Tunnel or ngrok) so a remote agent such as OpenCode, running elsewhere, can
# SSH in and operate on this machine -- with no public IP and no router
# port forwarding needed.

set -e

# sudo's PATH can omit /usr/local/bin, which made installed tools look missing.
export PATH="$PATH:/usr/local/sbin:/usr/local/bin"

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
# Root check
# --------------------------------------------------------------------
if [ "$EUID" -ne 0 ]; then
    error "Please run this script with sudo: sudo ./start-ssh.sh"
    exit 1
fi

if ! command -v apt-get &>/dev/null; then
    error "This script currently supports Debian/Ubuntu/Kali (apt-based) systems only."
    exit 1
fi

REAL_USER="${SUDO_USER:-$USER}"
REAL_HOME="$(getent passwd "$REAL_USER" | cut -d: -f6)"

# --------------------------------------------------------------------
# Install only what is missing (base packages, always needed for SSH)
# --------------------------------------------------------------------
MISSING=()
for pkg in openssh-server openssh-client curl; do
    if dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "ok installed"; then
        ok "${pkg} already installed."
    else
        MISSING+=("$pkg")
    fi
done

if [ "${#MISSING[@]}" -gt 0 ]; then
    info "Installing: ${MISSING[*]}"
    apt-get update -qq || warn "apt update reported errors (often a broken third-party repo). Trying to install anyway..."
    apt-get install -y -qq "${MISSING[@]}"
    ok "Installed: ${MISSING[*]}"
fi

# --------------------------------------------------------------------
# Configure sshd for simple password login
# --------------------------------------------------------------------
info "Configuring SSH for simple password login..."
SSHD_CONFIG="/etc/ssh/sshd_config"
BACKUP="${SSHD_CONFIG}.bak.$(date +%s)"
cp "$SSHD_CONFIG" "$BACKUP"

set_sshd_option() {
    local key="$1" value="$2"
    if grep -qE "^\s*#?\s*${key}\s+" "$SSHD_CONFIG"; then
        sed -i -E "s|^\s*#?\s*${key}\s+.*|${key} ${value}|" "$SSHD_CONFIG"
    else
        echo "${key} ${value}" >> "$SSHD_CONFIG"
    fi
}

set_sshd_option "PasswordAuthentication" "yes"
set_sshd_option "KbdInteractiveAuthentication" "yes"
set_sshd_option "PermitRootLogin" "prohibit-password"

systemctl enable ssh &>/dev/null || true
systemctl restart ssh
ok "SSH configured for password login (backup saved at ${BACKUP})."

# --------------------------------------------------------------------
# Helper to print the final summary
# --------------------------------------------------------------------
print_final() {
    # $1 provider, $2 menu number, $3 address cloud-agent.sh asks for, $4 manual command
    local provider="$1" choice="$2" address="$3" connect_hint="$4"
    echo
    echo -e "${GREEN}${BOLD}============================================================${RESET}"
    echo -e "${GREEN}${BOLD} Device is ready for CRAWYP!${RESET}"
    echo -e "${GREEN}${BOLD}============================================================${RESET}"
    echo -e "  Run ./cloud-agent.sh on your cloud shell and enter:"
    echo
    echo -e "  Provider : ${BOLD}${choice}${RESET}  (${provider})"
    echo -e "  Address  : ${BOLD}${address}${RESET}"
    echo -e "  Username : ${BOLD}${REAL_USER}${RESET}"
    echo
    echo -e "  Manual SSH test: ${connect_hint}"
    echo -e "${GREEN}${BOLD}============================================================${RESET}"
    echo
}

# --------------------------------------------------------------------
# Shared spinner + SSH liveness probe
# --------------------------------------------------------------------
spinner() {
    local frames='|/-\\' i=0 start=$SECONDS
    while kill -0 $$ 2>/dev/null; do
        printf '\r\033[K[%s] Waiting for the tunnel to go live (%ss)' "${frames:i++%4:1}" "$((SECONDS - start))"
        sleep 0.2
    done
}

stop_spinner() {
    [ -n "${SPIN_PID:-}" ] || return 0
    kill "$SPIN_PID" 2>/dev/null || true
    wait "$SPIN_PID" 2>/dev/null || true
    SPIN_PID=""
    printf '\r\033[K'
}

# $1 = ssh target (user@host), remaining args = extra ssh options
ssh_probe() {
    local target="$1"; shift
    local out
    out=$(timeout 15 ssh -o BatchMode=yes -o ConnectTimeout=8 \
        -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
        "$@" "$target" true 2>&1) && out="Permission denied"
    [[ "$out" == *"Permission denied"* ]]
}

# $1 = watchdog PID (tunnel process), remaining args passed straight to ssh_probe
wait_until_live() {
    local watchdog_pid="$1"; shift
    local i start=$SECONDS attempts=90

    info "Checking that the tunnel is reachable (this can take a minute or two)..."

    SPIN_PID=""
    if [ -t 1 ]; then
        spinner &
        SPIN_PID=$!
    fi

    for i in $(seq 1 "$attempts"); do
        if [ -n "$watchdog_pid" ] && ! kill -0 "$watchdog_pid" 2>/dev/null; then
            stop_spinner
            error "The tunnel process stopped. Check the output above and run the script again."
            return 1
        fi
        if ssh_probe "$@"; then
            stop_spinner
            ok "LIVE: SSH answered after $((SECONDS - start))s."
            return 0
        fi
        sleep 2
    done

    stop_spinner
    warn "Still not reachable after $((SECONDS - start))s. Check the tunnel output above."
    return 1
}

# ======================================================================
# Provider 1: Cloudflare Quick Tunnel (no account, random hostname)
# ======================================================================
run_cloudflare() {
    if command -v cloudflared &>/dev/null; then
        ok "cloudflared already installed."
    else
        info "Installing cloudflared..."
        ARCH=$(dpkg --print-architecture)
        case "$ARCH" in
            amd64) PKG_ARCH="amd64" ;;
            arm64) PKG_ARCH="arm64" ;;
            armhf) PKG_ARCH="arm" ;;
            *) error "Unsupported architecture: $ARCH"; exit 1 ;;
        esac
        TMP_DEB="/tmp/cloudflared-linux-${PKG_ARCH}.deb"
        curl -fsSL -o "$TMP_DEB" \
            "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-${PKG_ARCH}.deb"
        dpkg -i "$TMP_DEB" || apt-get -f install -y -qq
        rm -f "$TMP_DEB"
        ok "cloudflared installed."
    fi

    info "Starting a Cloudflare quick tunnel (random, temporary hostname)..."
    warn "Keep this terminal open. Closing it stops remote access."
    echo

    LOGFILE=$(mktemp)
    cloudflared tunnel --url tcp://localhost:22 2>&1 | tee "$LOGFILE" &
    CF_PID=$!

    HOSTNAME=""
    for i in $(seq 1 30); do
        HOSTNAME=$(grep -oE '[a-zA-Z0-9.-]+\.trycloudflare\.com' "$LOGFILE" | head -n1 || true)
        [ -n "$HOSTNAME" ] && break
        sleep 1
    done

    if [ -z "$HOSTNAME" ]; then
        error "Could not detect the tunnel hostname. Check the output above."
        wait "$CF_PID"
        exit 1
    fi

    if wait_until_live "$CF_PID" "${REAL_USER}@${HOSTNAME}" -o "ProxyCommand=cloudflared access ssh --hostname %h"; then
        print_final "Cloudflare Quick Tunnel" 1 "${HOSTNAME}" "ssh -o ProxyCommand='cloudflared access ssh --hostname %h' ${REAL_USER}@${HOSTNAME}"
    else
        warn "Not verified. Hostname: ${HOSTNAME}"
    fi
    wait "$CF_PID"
}

# ======================================================================
# Provider 2: ngrok (free account + authtoken; one-time setup, mandatory)
# ======================================================================
run_ngrok() {
    if command -v ngrok &>/dev/null; then
        ok "ngrok already installed."
    else
        info "Installing ngrok..."
        curl -fsSL https://ngrok-agent.s3.amazonaws.com/ngrok.asc \
            | tee /etc/apt/trusted.gpg.d/ngrok.asc >/dev/null
        echo "deb https://ngrok-agent.s3.amazonaws.com buster main" \
            | tee /etc/apt/sources.list.d/ngrok.list >/dev/null
        apt-get update -qq
        apt-get install -y -qq ngrok
        ok "ngrok installed."
    fi

    # sudo uses its own restricted PATH, so call ngrok by its full path.
    local NGROK_BIN
    NGROK_BIN="$(command -v ngrok || true)"
    if [ -z "$NGROK_BIN" ]; then
        NGROK_BIN="$(dpkg -L ngrok 2>/dev/null | grep -m1 '/bin/ngrok$' || true)"
    fi
    if [ -z "$NGROK_BIN" ]; then
        error "ngrok is installed but its binary was not found. Run: dpkg -L ngrok"
        exit 1
    fi
    info "Using ngrok at ${NGROK_BIN}"

    # ---- One-time authtoken setup (mandatory, like ngrok itself requires) ----
    if ! sudo -u "$REAL_USER" "$NGROK_BIN" config check &>/dev/null; then
        echo
        info "ngrok needs a free authtoken, set up once per machine."
        info "Get yours at: https://dashboard.ngrok.com/get-started/your-authtoken"
        local token=""
        while [ -z "$token" ]; do
            read -rp "$(echo -e "${BOLD}>${RESET} Paste your ngrok authtoken: ")" token
            [ -n "$token" ] || warn "An authtoken is required -- ngrok will not run without one."
        done
        sudo -u "$REAL_USER" "$NGROK_BIN" config add-authtoken "$token"
        if ! sudo -u "$REAL_USER" "$NGROK_BIN" config check &>/dev/null; then
            error "ngrok still isn't configured. Check the authtoken and re-run the script."
            exit 1
        fi
    fi
    ok "ngrok authtoken configured."

    info "Starting ngrok tcp tunnel on port 22..."
    warn "Keep this terminal open. Closing it stops remote access."
    echo

    LOGFILE=$(mktemp)
    sudo -u "$REAL_USER" "$NGROK_BIN" tcp 22 --log=stdout --log-format=logfmt > "$LOGFILE" 2>&1 &
    NGROK_PID=$!

    local PUBLIC_URL="" i
    for i in $(seq 1 30); do
        PUBLIC_URL=$(curl -fsS -m 3 http://127.0.0.1:4040/api/tunnels 2>/dev/null |
            grep -oE '"public_url":"tcp://[^"]+"' | head -n1 | sed -E 's/.*tcp:\/\/([^"]+)"/\1/' || true)
        [ -n "$PUBLIC_URL" ] && break
        if ! kill -0 "$NGROK_PID" 2>/dev/null; then
            error "ngrok exited before a tunnel came up. Check the output below:"
            cat "$LOGFILE"
            exit 1
        fi
        sleep 1
    done

    if [ -z "$PUBLIC_URL" ]; then
        error "Could not detect the ngrok public address. Check 'ngrok' output above."
        kill "$NGROK_PID" 2>/dev/null || true
        exit 1
    fi

    local NG_HOST="${PUBLIC_URL%%:*}" NG_PORT="${PUBLIC_URL##*:}"
    ok "ngrok tunnel: ${NG_HOST}:${NG_PORT}"

    if wait_until_live "$NGROK_PID" "${REAL_USER}@${NG_HOST}" -p "$NG_PORT"; then
        print_final "ngrok" 2 "${NG_HOST}:${NG_PORT}" "ssh -p ${NG_PORT} ${REAL_USER}@${NG_HOST}"
    else
        warn "Not verified. Address: ${NG_HOST}:${NG_PORT}"
    fi
    wait "$NGROK_PID"
}

# --------------------------------------------------------------------
# Menu
# --------------------------------------------------------------------
echo -e "${BOLD}Choose a tunnel provider:${RESET}"
echo "  1. Cloudflare Quick Tunnel - no account needed, random hostname"
echo "  2. ngrok                   - needs a free account + authtoken (one-time setup)"
read -rp "$(echo -e "${BOLD}>${RESET} Choose [1-2]: ")" MODE
echo

case "$MODE" in
    1) run_cloudflare ;;
    2) run_ngrok ;;
    *) error "Invalid choice."; exit 1 ;;
esac
