# Claude Code CCR Tailnet Setup

Set up a narrow inference endpoint for an existing Claude Code Router (CCR),
then point Claude Code clients on Windows, macOS, or Linux at it.

The host-side gateway runs on the machine that already runs CCR. It listens on
that host's Tailscale IPv4 address and accepts connections only from the client
Tailscale IPv4 address you add. It forwards only Claude inference routes to the
local CCR. The cross-platform client scripts use the configured tailnet URL by
default and merge settings into Claude Code's existing `settings.json`.

This does not install or update Claude Code, change CCR routing, or copy
provider API credentials to a client.

## Requirements

### CCR host

- Linux or WSL with a running systemd user manager.
- A working CCR listener at `127.0.0.1:3456`.
- Tailscale, Node.js, Python 3, and `curl`.

### Client device

- Claude Code is already installed.
- Tailscale is connected and has access to the CCR host on TCP port 3457.
- Windows: PowerShell 5.1 or later.
- macOS/Linux: Python 3.

## Owner setup on the CCR host

Download or clone this repository on the CCR host. Run `setup-host.sh` there and
enter the remote client's Tailscale IPv4 address when prompted:

```sh
./setup-host.sh
```

Or add the address directly:

```sh
./setup-host.sh add 100.80.12.34
```

The script checks that CCR is responding, binds the gateway to the host's
Tailscale IPv4 address on port 3457, adds the supplied client address to the
application allowlist, and starts a separate systemd user service. It does not
restart or edit CCR. The endpoint URL is:

```text
http://100.68.181.39:3457
```

The host-side gateway only forwards `GET /v1/models`, `POST /v1/messages`, and
`POST /v1/messages/count_tokens`. It does not expose CCR's management routes.
The client IP allowlist is stored with user-only file permissions.

To revoke an address from the gateway:

```sh
./setup-host.sh remove 100.80.12.34
```

Also remove or revoke the corresponding Tailscale share or access-policy grant.
The host script configures the gateway allowlist; the Tailscale owner still
needs to share the CCR host with the recipient or grant the intended member
access to TCP port 3457. Tailscale shares expose only the shared machine, and
custom access policies must allow the desired connection. See the [Tailscale
sharing guide](https://tailscale.com/docs/features/sharing) and [access control
guide](https://tailscale.com/docs/features/access-control/grants).

## Client setup

Download the repo on the client's Windows, macOS, or Linux device.

On Windows, run in PowerShell:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\setup.ps1
```

On macOS or Linux:

```sh
chmod +x setup.sh
./setup.sh
```

The client script uses the tailnet address above, first checks that `/v1/models` is
reachable, sets the default model to `glm-5.3-flash[1m]`, merges the CCR settings,
and backs up an existing settings file before changing it. It does not prompt
for a provider API key. The `[1m]` suffix tells Claude Code to use GLM 5.3
Flash's documented 1M-token context window; Claude Code strips it from the
model ID sent through CCR. `ANTHROPIC_AUTH_TOKEN` defaults to the non-secret
placeholder `test`, matching the current CCR client
configuration; network access is controlled by Tailscale and the host-side IP
allowlist. The script also starts Claude Code in Manual permission mode and
disables Auto mode, so tool actions use normal approval prompts and do not call
Auto mode's classifier.

To use another CCR endpoint or model, set environment variables before running
the client script:

```text
CCR_BASE_URL
CCR_MODEL
CCR_SONNET_MODEL
CCR_OPUS_MODEL
CCR_FABLE_MODEL
CCR_HAIKU_MODEL
CCR_FAST_MODEL
CCR_CLIENT_TOKEN
CLAUDE_SETTINGS_PATH
```

All unrelated settings remain intact. The existing config is backed up beside
`settings.json` with a `.backup-<timestamp>` suffix. Restore that file to undo
the client configuration.

## Security model

- Tailscale encrypts traffic between authorized devices.
- The gateway binds only to the CCR host's Tailscale address.
- The gateway checks the connecting client's Tailscale IPv4 address.
- Only the three inference/model-discovery routes listed above are forwarded.
- Provider API credentials stay in the CCR server's configuration.
- The example `test` value is a Claude client compatibility token, not a
  provider credential or a substitute for Tailscale access control.

Do not expose the gateway port to the public internet.
