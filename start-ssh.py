#!/usr/bin/env python3
"""
CRAWYP - start-ssh.py
Connect Remote Agent With Your PC
Developed by IMApurbo

Sets up OpenSSH (simple password login) on this device and exposes it
through a Cloudflare Tunnel (quick or permanent hostname) so a remote
agent such as OpenCode, running elsewhere, can SSH in and operate on
this machine -- with no public IP and no router port forwarding needed.
"""

import os
import re
import shutil
import subprocess
import sys
import time

# ----------------------------- UI helpers -----------------------------

class C:
    R = "\033[0m"
    B = "\033[1m"
    CYAN = "\033[96m"
    GREEN = "\033[92m"
    YELLOW = "\033[93m"
    RED = "\033[91m"
    DIM = "\033[2m"


def banner():
    print(f"""{C.CYAN}{C.B}
   ██████ ██████   █████  ██     ██ ██    ██ ██████
  ██      ██   ██ ██   ██ ██     ██  ██  ██  ██   ██
  ██      ██████  ███████ ██  █  ██   ████   ██████
  ██      ██   ██ ██   ██ ██ ███ ██    ██    ██
   ██████ ██   ██ ██   ██  ███ ███     ██    ██
{C.R}{C.DIM}  Connect Remote Agent With Your PC{C.R}
{C.DIM}  Developed by IMApurbo{C.R}
""")


def info(msg):
    print(f"{C.CYAN}[*]{C.R} {msg}")


def ok(msg):
    print(f"{C.GREEN}[OK]{C.R} {msg}")


def warn(msg):
    print(f"{C.YELLOW}[!]{C.R} {msg}")


def err(msg):
    print(f"{C.RED}[ERROR]{C.R} {msg}")


def ask(prompt, default=None):
    suffix = f" [{default}]" if default else ""
    val = input(f"{C.B}>{C.R} {prompt}{suffix}: ").strip()
    return val or default


def ask_choice(prompt, options):
    print(f"{C.B}{prompt}{C.R}")
    for i, opt in enumerate(options, 1):
        print(f"  {i}. {opt}")
    while True:
        choice = input(f"{C.B}>{C.R} Choose [1-{len(options)}]: ").strip()
        if choice.isdigit() and 1 <= int(choice) <= len(options):
            return int(choice)
        warn("Invalid choice, try again.")


def run(cmd, check=True, capture=False, shell=False):
    if isinstance(cmd, str) and not shell:
        cmd = cmd.split()
    return subprocess.run(
        cmd,
        shell=shell,
        check=check,
        text=True,
        capture_output=capture,
    )


# ----------------------------- setup steps -----------------------------

def require_root():
    if os.geteuid() != 0:
        err("Please run this script with sudo: sudo python3 start-ssh.py")
        sys.exit(1)


def install_openssh():
    info("Installing OpenSSH server...")
    run("apt-get update -qq")
    run("apt-get install -y -qq openssh-server")
    ok("OpenSSH server installed.")


def configure_sshd():
    info("Configuring SSH for simple password login...")
    path = "/etc/ssh/sshd_config"
    backup = f"{path}.bak.{int(time.time())}"
    shutil.copy(path, backup)

    with open(path, "r") as f:
        lines = f.readlines()

    settings = {
        "PasswordAuthentication": "yes",
        "KbdInteractiveAuthentication": "yes",
        "PermitRootLogin": "prohibit-password",
    }
    seen = set()
    new_lines = []
    for line in lines:
        key_match = re.match(r"^#?\s*(\S+)\s+\S+", line)
        if key_match and key_match.group(1) in settings:
            key = key_match.group(1)
            new_lines.append(f"{key} {settings[key]}\n")
            seen.add(key)
        else:
            new_lines.append(line)

    for key, value in settings.items():
        if key not in seen:
            new_lines.append(f"{key} {value}\n")

    with open(path, "w") as f:
        f.writelines(new_lines)

    run("systemctl enable ssh", check=False)
    run("systemctl restart ssh")
    ok(f"SSH configured for password login (backup saved at {backup}).")


def install_cloudflared():
    if shutil.which("cloudflared"):
        ok("cloudflared already installed.")
        return

    info("Installing cloudflared...")
    arch = run("dpkg --print-architecture", capture=True).stdout.strip()
    arch_map = {"amd64": "amd64", "arm64": "arm64", "armhf": "arm"}
    pkg_arch = arch_map.get(arch)
    if not pkg_arch:
        err(f"Unsupported architecture: {arch}")
        sys.exit(1)

    deb_path = f"/tmp/cloudflared-linux-{pkg_arch}.deb"
    url = f"https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-{pkg_arch}.deb"
    run(f"curl -fsSL -o {deb_path} {url}")
    run(f"dpkg -i {deb_path}", check=False)
    run("apt-get -f install -y -qq", check=False)
    os.remove(deb_path)
    ok("cloudflared installed.")


def run_quick_tunnel():
    info("Starting a quick tunnel (random, temporary hostname)...")
    warn("Keep this terminal open. Closing it stops remote access.")
    print()
    proc = subprocess.Popen(
        ["cloudflared", "tunnel", "--url", "tcp://localhost:22"],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    hostname = None
    pattern = re.compile(r"https://([a-zA-Z0-9.-]+\.trycloudflare\.com)")
    for line in proc.stdout:
        print(C.DIM + line.rstrip() + C.R)
        if not hostname:
            m = pattern.search(line)
            if m:
                hostname = m.group(1)
                print_final(hostname, permanent=False)
    proc.wait()


def run_permanent_tunnel():
    cf_dir = os.path.expanduser("~/.cloudflared")
    cert_path = os.path.join(cf_dir, "cert.pem")

    if not os.path.exists(cert_path):
        info("You need to authorize cloudflared with your free Cloudflare account.")
        info("Run the command below, open the printed URL in ANY browser, and log in:")
        print()
        run("cloudflared tunnel login", check=False)
        ask("Press Enter once you've completed the login in your browser")
        if not os.path.exists(cert_path):
            err("Login not detected. Re-run the script once you've logged in.")
            sys.exit(1)
    ok("Cloudflare account authorized.")

    tunnel_name = ask("Name for this tunnel", default="crawyp-device")
    hostname = ask("Permanent hostname to use (must be on a domain added to your Cloudflare account), e.g. ssh.yourdomain.com")

    info(f"Creating tunnel '{tunnel_name}'...")
    result = run(f"cloudflared tunnel create {tunnel_name}", check=False, capture=True)
    print(result.stdout)
    if result.returncode != 0 and "already exists" not in (result.stderr or ""):
        err("Failed to create tunnel. See output above.")
        sys.exit(1)

    list_result = run("cloudflared tunnel list", capture=True)
    tunnel_id = None
    for line in list_result.stdout.splitlines():
        if tunnel_name in line:
            tunnel_id = line.split()[0]
            break
    if not tunnel_id:
        err("Could not determine tunnel ID.")
        sys.exit(1)

    cred_file = os.path.join(cf_dir, f"{tunnel_id}.json")
    config_path = os.path.join(cf_dir, "config.yml")
    with open(config_path, "w") as f:
        f.write(f"""tunnel: {tunnel_id}
credentials-file: {cred_file}

ingress:
  - hostname: {hostname}
    service: tcp://localhost:22
  - service: http_status:404
""")
    ok(f"Config written to {config_path}")

    info("Routing DNS...")
    run(f"cloudflared tunnel route dns {tunnel_name} {hostname}", check=False)

    make_service = ask("Install as a systemd service so it survives reboots? (y/n)", default="y")
    if make_service.lower().startswith("y"):
        run("cloudflared service install", check=False)
        run("systemctl enable --now cloudflared", check=False)
        ok("Tunnel installed as a systemd service (cloudflared.service).")
        print_final(hostname, permanent=True)
        return

    print_final(hostname, permanent=True)
    warn("Keep this terminal open. Closing it stops remote access.")
    run(f"cloudflared tunnel run {tunnel_name}", check=False)


def print_final(hostname, permanent):
    kind = "Permanent" if permanent else "Quick (temporary)"
    print(f"""
{C.GREEN}{C.B}============================================================{C.R}
{C.GREEN}{C.B} Device is ready for CRAWYP!{C.R}
{C.GREEN}{C.B}============================================================{C.R}
  Tunnel type : {kind}
  Hostname    : {C.B}{hostname}{C.R}
  SSH user    : {os.environ.get('SUDO_USER') or os.environ.get('USER')}

  Copy this hostname into cloud-agent.sh on your cloud shell to
  connect your AI agent (e.g. OpenCode) to this device.
{C.GREEN}{C.B}============================================================{C.R}
""")


def main():
    banner()
    require_root()

    if not shutil.which("apt-get"):
        err("This script currently supports Debian/Ubuntu/Kali (apt-based) systems only.")
        sys.exit(1)

    install_openssh()
    configure_sshd()
    install_cloudflared()

    print()
    choice = ask_choice(
        "Choose a tunnel mode:",
        [
            "Quick tunnel - instant, free, random hostname (changes every run)",
            "Permanent tunnel - stable hostname on your own domain (needs a free Cloudflare account)",
        ],
    )

    print()
    if choice == 1:
        run_quick_tunnel()
    else:
        run_permanent_tunnel()


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("\nStopped.")
        sys.exit(0)
