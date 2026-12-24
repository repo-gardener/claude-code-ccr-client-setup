# Claude Code CCR Client Setup

Configure an existing Claude Code installation to send requests to an existing
Claude Code Router (CCR) endpoint on Windows, macOS, or Linux.

The setup merges CCR settings into Claude Code's existing `settings.json` and
keeps unrelated settings. It makes a timestamped backup before changing an
existing file. It does not install or update Claude Code, create a CCR server,
or copy provider API credentials to the client.

## Requirements

- Claude Code is already installed.
- You can reach the CCR endpoint from this device, for example through Tailscale
  or a private LAN.
- You have a CCR **client token**. This is separate from the provider API keys
  configured on the CCR server.
- macOS/Linux: Python 3.
- Windows: PowerShell 5.1 or later.

Keep the CCR endpoint private. Do not expose it to the public internet unless a
separate, appropriately secured gateway protects it.

## Download and run

Clone the repository:

```sh
git clone https://github.com/repo-gardener/claude-code-ccr-client-setup.git
cd claude-code-ccr-client-setup
```

On macOS or Linux:

```sh
chmod +x setup.sh
./setup.sh
```

On Windows, open PowerShell in the downloaded directory and run:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\setup.ps1
```

The scripts ask for the CCR base URL, a client token, and the default model. The
token prompt is hidden. The token is stored in the user's Claude Code settings
because Claude Code sends it with client requests; provider credentials remain
on the CCR server.

## Non-interactive setup

Set `CCR_BASE_URL`, `CCR_CLIENT_TOKEN`, and optionally `CCR_MODEL` before
running the platform script. Model tier defaults can also be set with
`CCR_SONNET_MODEL`, `CCR_OPUS_MODEL`, `CCR_FABLE_MODEL`, `CCR_HAIKU_MODEL`, and
`CCR_FAST_MODEL`.

macOS/Linux example:

```sh
CCR_BASE_URL='https://ccr.example.ts.net' \
CCR_CLIENT_TOKEN='your-revocable-client-token' \
CCR_MODEL='glm-5.3-flash' \
./setup.sh
```

PowerShell example:

```powershell
$env:CCR_BASE_URL = 'https://ccr.example.ts.net'
$env:CCR_CLIENT_TOKEN = 'your-revocable-client-token'
$env:CCR_MODEL = 'glm-5.3-flash'
.\setup.ps1
Remove-Item Env:CCR_CLIENT_TOKEN
```

The default settings match a CCR configured with GLM routes. Change the model
environment variables when your CCR uses different model IDs. The scripts also
accept `CLAUDE_SETTINGS_PATH` to target a non-default Claude Code settings file.

## What changes

The scripts update these Claude Code settings:

- CCR base URL and client token
- Default Sonnet, Opus, Haiku, Fable, and fast model IDs
- Default selected model
- Gateway model discovery

All other top-level and environment settings are preserved. The original file
is backed up next to `settings.json` with a `.backup-<timestamp>` suffix. To
undo the change, restore the backup while Claude Code is closed.

## Verify

Check the saved settings and confirm the endpoint is reachable. Then start a
short Claude Code session and select the configured CCR model. The setup script
does not launch Claude Code or change its installed version.
