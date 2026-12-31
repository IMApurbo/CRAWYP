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

No cloud machine yet? See [Use Google Colab from your terminal](#use-google-colab-from-your-terminal).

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

## Use Google Colab from your terminal

You can use a Colab runtime as the cloud machine with the [Google Colab CLI](https://github.com/googlecolab/google-colab-cli), without opening a notebook.

> **Note:** Colab does not allow SSH shells on free runtimes without a positive compute unit balance, and may end them without warning. Use a paid balance for this method. See the [Colab FAQ](https://research.google.com/colaboratory/faq.html).

You need Linux or macOS (Windows is not supported), Python 3.12 or newer, and an SSH client. Run these in a second terminal on your PC, while `start-ssh.sh` keeps running in the first.

**1. Create an SSH key** (skip if `~/.ssh/id_ed25519` already exists). Colab does not accept RSA keys.

```bash
ssh-keygen -t ed25519
```

**2. Install the CLI**

```bash
pip install google-colab-cli --break-system-packages
```

If `colab` is then not found, add pip's user directory to your PATH: `export PATH="$HOME/.local/bin:$PATH"`.

**3. Start a runtime and open a shell** (the first run asks you to sign in to Google)

```bash
colab new
colab ssh
```

**4. Run CRAWYP inside that shell** using the commands in [step 2](#2-on-the-cloud-machine).

**5. Stop the runtime when you are done.** Type `exit` to leave the shell, then:

```bash
colab stop
```

Closing the shell does not stop the runtime, and it keeps using compute units until you do. Stopping it erases the VM, so run `cloud-agent.sh` again in your next session.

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
- **Cloud shell:** any Linux-based shell with `bash`, `ssh`, `curl`, Node.js/npm (installed with apt if missing), and internet access (Google Cloud Shell, GitHub Codespaces, Google Colab with compute units, a VPS, etc.).

---

## License

MIT

## Credits

Built by **IMApurbo**.
