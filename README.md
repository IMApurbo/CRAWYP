# CRAWYP

**C**onnect **R**emote **A**gent **W**ith **Y**our **P**C

Run an AI coding agent ([OpenCode](https://opencode.ai)) in a cloud shell, while it reads and edits files and runs commands **on your own computer** — even if that computer sits behind NAT/CGNAT with no public IP, no port forwarding, and no router config.

CRAWYP does this by chaining two small scripts around a [Cloudflare Tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/):

```
Your PC (start-ssh.sh)  --->  Cloudflare Tunnel  <---  Cloud shell (cloud-agent.sh)
OpenSSH + cloudflared                                  OpenCode CLI + SSH key
```

Your device never opens an inbound port and never needs a public IP. The connection is always initiated *from* your device outward to Cloudflare.

Both scripts are plain **bash** — nothing else to install to run them.

---

## What it actually does

1. **On your PC** (`start-ssh.sh`): installs OpenSSH and `cloudflared`, then opens a tunnel.
2. **On a cloud machine** (`cloud-agent.sh`): installs `cloudflared` and OpenCode (via npm) there, sets up an SSH key for your PC, downloads `AGENTS.md` from this repo to `~/.config/opencode/AGENTS.md` (replacing any existing file there), and starts the OpenCode terminal interface. OpenCode runs in the cloud and works on your PC with `ssh crawyp`. Nothing from OpenCode is needed on the PC.

---

## Quick start

### 1. On your PC

```bash
curl -fsSL https://raw.githubusercontent.com/IMApurbo/CRAWYP/main/start-ssh.sh -o start-ssh.sh
chmod +x start-ssh.sh
sudo ./start-ssh.sh
```

Copy the hostname it prints and keep the terminal open.

### 2. On the cloud machine

```bash
curl -fsSL https://raw.githubusercontent.com/IMApurbo/CRAWYP/main/cloud-agent.sh -o cloud-agent.sh
chmod +x cloud-agent.sh
./cloud-agent.sh
```

Enter the hostname and your PC username. You type your PC password once, to install the SSH key. OpenCode then opens. Use `/models` to pick a model or `/connect` to add a provider.

To reopen it later:

```bash
cd ~/crawyp-workspace && opencode
```

A quick tunnel gets a new hostname after each restart, so run `cloud-agent.sh` again when it changes.

### Prompt for an AI agent

After `cloud-agent.sh` has run, give this to an agent on the same cloud machine:

```
Connect to my PC with `ssh crawyp` (key login is set up), do all tasks there using `ssh crawyp '<command>'`, and ask me before deleting anything or changing system settings.
```

---

## Troubleshooting

- **`apt update` fails on a third-party repo** (for example `pkg.cloudflareclient.com ... kali-rolling`): disable or fix that repo in `/etc/apt/`.
- **`no such host`:** check that `start-ssh.sh` is still running and the hostname is current. The script also waits and tries Cloudflare DNS.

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
| `start-ssh.sh` | Your PC | Installs OpenSSH + cloudflared, enables password login, opens the tunnel |
| `cloud-agent.sh` | Cloud machine | Installs OpenCode, sets up key-based SSH to your PC, starts the CLI |

---

## Security notes

- `start-ssh.sh` enables SSH password login on a publicly reachable tunnel. Use a long, unique password. After the key is installed, consider turning password login off.
- The agent can run commands on your PC as your user. Review what it asks to do.
- The key stays on the cloud machine. To revoke it, remove the line ending in `crawyp-cloud` from `~/.ssh/authorized_keys` on your PC.
- Your provider's terms may restrict remote shells (Google Colab's free tier does).

---

## Requirements

- **Device:** Debian/Ubuntu/Kali-based Linux, `sudo` access, `bash`, internet access.
- **Cloud shell:** any Linux-based shell with `bash`, `ssh`, `curl`, Node.js/npm (installed with apt if missing), and internet access (Google Cloud Shell, GitHub Codespaces, a VPS, etc.).
- **Permanent tunnels only:** a free Cloudflare account and a domain added to it.

---

## License

MIT

## Credits

Built by **IMApurbo**.
