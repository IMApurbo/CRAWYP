#!/bin/bash
#
# CRAWYP - start-ssh.sh
# Connect Remote Agent With Your PC
# Developed by IMApurbo
#
# Sets up OpenSSH (simple password login) on this device and exposes it
# through a Cloudflare Tunnel (quick or permanent hostname) so a remote
# agent such as OpenCode, running elsewhere, can SSH in and operate on
# this machine -- with no public IP and no router port forwarding needed.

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

# --------------------------------------------------------------------
# Install OpenSSH
# --------------------------------------------------------------------
info "Installing OpenSSH server..."
apt-get update -qq || warn "apt update reported errors (often a broken third-party repo). Trying to install anyway..."
apt-get install -y -qq openssh-server
ok "OpenSSH server installed."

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
# Install cloudflared
# --------------------------------------------------------------------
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

# --------------------------------------------------------------------
# Helper to print the final summary
# --------------------------------------------------------------------
print_final() {
    local hostname="$1" kind="$2"
    echo
    echo -e "${GREEN}${BOLD}============================================================${RESET}"
    echo -e "${GREEN}${BOLD} Device is ready for CRAWYP!${RESET}"
    echo -e "${GREEN}${BOLD}============================================================${RESET}"
    echo -e "  Tunnel type : ${kind}"
    echo -e "  Hostname    : ${BOLD}${hostname}${RESET}"
    echo -e "  SSH user    : ${BOLD}${REAL_USER}${RESET}"
    echo
    echo -e "  Copy this hostname into cloud-agent.sh on your cloud shell to"
    echo -e "  connect your AI agent (e.g. OpenCode) to this device."
    echo -e "${GREEN}${BOLD}============================================================${RESET}"
    echo
}

# --------------------------------------------------------------------
# Quick tunnel (free, random, temporary hostname)
# --------------------------------------------------------------------
run_quick_tunnel() {
    info "Starting a quick tunnel (random, temporary hostname)..."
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

    print_final "$HOSTNAME" "Quick (temporary)"
    wait "$CF_PID"
}

# --------------------------------------------------------------------
# Permanent tunnel (stable hostname on your own domain)
# --------------------------------------------------------------------
run_permanent_tunnel() {
    local cf_dir="/root/.cloudflared"
    [ -n "$SUDO_USER" ] && cf_dir="$(getent passwd "$SUDO_USER" | cut -d: -f6)/.cloudflared"
    local cert_path="${cf_dir}/cert.pem"

    if [ ! -f "$cert_path" ]; then
        info "You need to authorize cloudflared with your free Cloudflare account."
        info "Open the URL it prints below in ANY browser and log in:"
        echo
        sudo -u "${SUDO_USER:-root}" cloudflared tunnel login || true
        read -rp "$(echo -e "${BOLD}>${RESET} Press Enter once you've completed the login in your browser: ")"
        if [ ! -f "$cert_path" ]; then
            error "Login not detected. Re-run the script once you've logged in."
            exit 1
        fi
    fi
    ok "Cloudflare account authorized."

    read -rp "$(echo -e "${BOLD}>${RESET} Name for this tunnel [crawyp-device]: ")" TUNNEL_NAME
    TUNNEL_NAME="${TUNNEL_NAME:-crawyp-device}"
    read -rp "$(echo -e "${BOLD}>${RESET} Permanent hostname (must be on a domain added to your Cloudflare account), e.g. ssh.yourdomain.com: ")" HOSTNAME

    if [ -z "$HOSTNAME" ]; then
        error "A hostname is required."
        exit 1
    fi

    info "Creating tunnel '${TUNNEL_NAME}'..."
    sudo -u "${SUDO_USER:-root}" cloudflared tunnel create "$TUNNEL_NAME" || true

    TUNNEL_ID=$(sudo -u "${SUDO_USER:-root}" cloudflared tunnel list | awk -v name="$TUNNEL_NAME" '$2==name {print $1}')
    if [ -z "$TUNNEL_ID" ]; then
        error "Could not determine tunnel ID."
        exit 1
    fi

    CONFIG_PATH="${cf_dir}/config.yml"
    CRED_FILE="${cf_dir}/${TUNNEL_ID}.json"

    cat > "$CONFIG_PATH" <<EOF
tunnel: ${TUNNEL_ID}
credentials-file: ${CRED_FILE}

ingress:
  - hostname: ${HOSTNAME}
    service: tcp://localhost:22
  - service: http_status:404
EOF
    [ -n "$SUDO_USER" ] && chown "$SUDO_USER" "$CONFIG_PATH"
    ok "Config written to ${CONFIG_PATH}"

    info "Routing DNS..."
    sudo -u "${SUDO_USER:-root}" cloudflared tunnel route dns "$TUNNEL_NAME" "$HOSTNAME" || true

    read -rp "$(echo -e "${BOLD}>${RESET} Install as a systemd service so it survives reboots? (y/n) [y]: ")" MAKE_SERVICE
    MAKE_SERVICE="${MAKE_SERVICE:-y}"

    if [[ "$MAKE_SERVICE" =~ ^[Yy] ]]; then
        cloudflared service install --config "$CONFIG_PATH" || true
        systemctl enable --now cloudflared
        ok "Tunnel installed as a systemd service (cloudflared.service)."
        print_final "$HOSTNAME" "Permanent"
    else
        print_final "$HOSTNAME" "Permanent"
        warn "Keep this terminal open. Closing it stops remote access."
        sudo -u "${SUDO_USER:-root}" cloudflared tunnel --config "$CONFIG_PATH" run "$TUNNEL_NAME"
    fi
}

# --------------------------------------------------------------------
# Menu
# --------------------------------------------------------------------
echo -e "${BOLD}Choose a tunnel mode:${RESET}"
echo "  1. Quick tunnel     - instant, free, random hostname (changes every run)"
echo "  2. Permanent tunnel - stable hostname on your own domain (needs a free Cloudflare account)"
read -rp "$(echo -e "${BOLD}>${RESET} Choose [1-2]: ")" MODE
echo

case "$MODE" in
    1) run_quick_tunnel ;;
    2) run_permanent_tunnel ;;
    *) error "Invalid choice."; exit 1 ;;
esac
