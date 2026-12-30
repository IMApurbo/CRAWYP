# CRAWYP

**C**onnect **R**emote **A**gent **W**ith **Y**our **P**C

Run an AI coding agent ([OpenCode](https://opencode.ai)) in a cloud shell, while it reads and edits files and runs commands **on your own computer** — even if that computer sits behind NAT/CGNAT with no public IP, no port forwarding, and no router config.

CRAWYP does this with two small scripts joined by a tunnel: [Cloudflare Quick Tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/) or [ngrok](https://ngrok.com).

```
Your PC (start-ssh.sh)  --->  Cloudflare or ngrok  <---  Cloud shell (cloud-agent.sh)
OpenSSH + tunnel agent                                   OpenCode CLI + SSH key
```

Your device never needs a public IP or router setup. The tunnel is opened from your device outward.

Both scripts are plain **bash** — nothing else to install to run them.

---

## What it actually does

1. **On your PC** (`start-ssh.sh`): installs OpenSSH and the tunnel you choose (`cloudflared` or `ngrok`) if missing, then opens it.
2. **On a cloud machine** (`cloud-agent.sh`): installs OpenCode (via npm) there, plus `cloudflared` for a Cloudflare tunnel, sets up an SSH key for your PC, downloads `AGENTS.md` from this repo to `~/.config/opencode/AGENTS.md` (replacing any existing file there), and starts the OpenCode terminal interface. OpenCode runs in the cloud and works on your PC with `ssh crawyp`. Nothing from OpenCode is needed on the PC.

---

## Quick start

### 1. On your PC

```bash
curl -fsSL https://raw.githubusercontent.com/IMApurbo/CRAWYP/main/start-ssh.sh -o start-ssh.sh
chmod +x start-ssh.sh
sudo ./start-ssh.sh
```

Choose a provider, copy the address it prints and keep the terminal open.

### 2. On the cloud machine

```bash
curl -fsSL https://raw.githubusercontent.com/IMApurbo/CRAWYP/main/cloud-agent.sh -o cloud-agent.sh
chmod +x cloud-agent.sh
./cloud-agent.sh
```

Choose the same provider, then enter the address and your PC username. You type your PC password once, to install the SSH key. OpenCode then opens. Use `/models` to pick a model or `/connect` to add a provider.

To reopen it later:

```bash
cd ~/crawyp-workspace && opencode
```

The address can change after a restart, so run `cloud-agent.sh` again when it does.

### Prompt for an AI agent

After `cloud-agent.sh` has run, give this to an agent on the same cloud machine:

```
Connect to my PC with `ssh crawyp` (key login is set up), do all tasks there using `ssh crawyp '<command>'`, and ask me before deleting anything or changing system settings.
```

---

## Troubleshooting

- **`apt update` fails on a third-party repo** (for example `pkg.cloudflareclient.com ... kali-rolling`): disable or fix that repo in `/etc/apt/`.
- **`no such host` (Cloudflare):** check that `start-ssh.sh` is still running and the hostname is current. The script also waits and tries Cloudflare DNS.
- **`ERR_NGROK_8013` (ngrok):** add a card to your ngrok account to verify it before using TCP tunnels.

---

## Tunnel providers

| Provider | Address | Setup |
|---|---|---|
| **Cloudflare Quick Tunnel** | random `xxxx.trycloudflare.com` | no account needed; `cloudflared` on both machines |
| **ngrok** | `host:port`, e.g. `0.tcp.in.ngrok.io:12345` | free account and authtoken; TCP may require card verification |

---

## Files in this repo

| File | Runs where | Purpose |
|---|---|---|
| `start-ssh.sh` | Your PC | Installs OpenSSH + the tunnel agent, enables password login, opens the tunnel |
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

---

## License

MIT

## Credits

Built by **IMApurbo**.
