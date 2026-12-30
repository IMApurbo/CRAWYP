# CRAWYP

**C**onnect **R**emote **A**gent **W**ith **Y**our **P**C

Run an AI coding agent ([OpenCode](https://opencode.ai)) from a browser-based cloud shell, while it reads and edits files and runs commands **on your own computer** — even if that computer sits behind NAT/CGNAT with no public IP, no port forwarding, and no router config.

CRAWYP does this by chaining two small scripts around a [Cloudflare Tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/):

```
 ┌─────────────────────┐        outbound-only         ┌──────────────────────┐        SSH over tunnel        ┌───────────────────────┐
 │   Your PC (device)  │ ───────────────────────────▶ │   Cloudflare Edge    │ ◀───────────────────────────  │   Cloud Shell (agent) │
 │  start-ssh.sh        │   cloudflared quick/named    │  *.trycloudflare.com │   cloudflared access tcp      │  cloud-agent.sh       │
 │  openssh + cloudflared│   tunnel (no open ports)    │  or your own domain  │                                │  installs + runs       │
 │                      │                               │                      │                                │  OpenCode remotely     │
 └─────────────────────┘                               └──────────────────────┘                                └───────────────────────┘
```

Your device never opens an inbound port and never needs a public IP. The connection is always initiated *from* your device outward to Cloudflare.

Both scripts are plain **bash** — nothing else to install to run them.

---

## What it actually does

1. **On your PC** (`start-ssh.sh`): installs & configures OpenSSH with simple password login, installs `cloudflared`, and opens a tunnel — either a free throwaway hostname (`*.trycloudflare.com`) or a permanent hostname on a domain you own.
2. **On a cloud shell / cloud VM** (`cloud-agent.sh`): asks for that hostname, installs `cloudflared` there too, wires up SSH to go through the tunnel, installs OpenCode **on your device** over that SSH link, and starts `opencode serve`/`opencode web` **remotely** with the port forwarded back to the cloud shell — so you open a browser tab in the cloud and OpenCode is actually operating on your real files, on your real machine.

---

## Quick start

### 1. On your PC (the device OpenCode will control)

```bash
curl -fsSL https://raw.githubusercontent.com/IMApurbo/CRAWYP/main/start-ssh.sh -o start-ssh.sh
chmod +x start-ssh.sh
sudo ./start-ssh.sh
```

or with `wget`:

```bash
wget -q https://raw.githubusercontent.com/IMApurbo/CRAWYP/main/start-ssh.sh
chmod +x start-ssh.sh
sudo ./start-ssh.sh
```

Follow the interactive prompts. At the end it prints a **hostname** — copy it.

### 2. In your cloud shell (Google Cloud Shell, GitHub Codespaces, a cloud VM, etc.)

```bash
curl -fsSL https://raw.githubusercontent.com/IMApurbo/CRAWYP/main/cloud-agent.sh -o cloud-agent.sh
chmod +x cloud-agent.sh
./cloud-agent.sh
```

Paste in the hostname from step 1 and your device's SSH username/password when asked. When it finishes you'll see:

```
✅ Everything is set up!

  SSH into your device anytime with:   ssh crawyp
  OpenCode web UI:                     http://localhost:4096

Enjoy your OpenCode, running on your own PC!
```

Open that local URL in the cloud shell's web preview / port-forward panel, and you're driving OpenCode on your own machine from anywhere.

> Replace `IMApurbo/CRAWYP` in the URLs above with your actual GitHub path once you've pushed this repo.

---

## Tunnel modes

| Mode | Hostname | Setup | Best for |
|---|---|---|---|
| **Quick tunnel** | random `xxxx.trycloudflare.com` | zero setup, no account needed | testing, one-off sessions |
| **Permanent tunnel** | a hostname on a domain you own, e.g. `ssh.yourdomain.com` | free Cloudflare account + your domain added to Cloudflare DNS | daily use — hostname never changes, can run as a systemd service so it survives reboots |

`start-ssh.sh` asks which one you want and walks you through either path interactively. Quick tunnels get a new random hostname every time they're started; permanent tunnels keep the same hostname forever (until you delete the tunnel).

---

## Files in this repo

| File | Runs where | Purpose |
|---|---|---|
| `start-ssh.sh` | Your PC / device | Installs OpenSSH + cloudflared, configures password login, opens the tunnel |
| `cloud-agent.sh` | Cloud shell / cloud VM | Connects through the tunnel, installs & launches OpenCode on your device, forwards its web UI to the cloud machine |

---

## Security notes

- Password-based SSH is simple but weaker than key-based auth. Use a strong password. Consider switching `PasswordAuthentication` to `no` and using SSH keys once you've got things working, and/or installing `fail2ban`.
- `cloud-agent.sh` can set `OPENCODE_SERVER_PASSWORD` so the OpenCode server requires HTTP basic auth even though it's only reachable from your own cloud shell session.
- Nothing here opens an inbound port on your router or firewall. All traffic goes outbound from your device to Cloudflare's edge, which is what keeps this safe to use without a public IP.
- Quick tunnel hostnames are public but effectively unguessable (random) and temporary; they're still protected by your SSH password.

---

## Requirements

- **Device:** Debian/Ubuntu/Kali-based Linux, `sudo` access, `bash`, internet access.
- **Cloud shell:** any Linux-based shell with `bash`, `ssh`, and internet access (Google Cloud Shell, GitHub Codespaces, a VPS, etc.).
- **Permanent tunnels only:** a free Cloudflare account and a domain added to it.

---

## License

MIT

## Credits

Built by **IMApurbo**.
