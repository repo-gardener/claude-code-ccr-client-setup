#!/usr/bin/env python3
"""Configure Claude Code to use an existing Claude Code Router endpoint."""

from __future__ import annotations

import json
import os
import sys
import tempfile
from datetime import datetime
from pathlib import Path
from typing import NoReturn
from urllib.error import URLError
from urllib.request import Request, urlopen
from urllib.parse import urlsplit


MODEL_DEFAULTS = {
    "ANTHROPIC_DEFAULT_SONNET_MODEL": ("CCR_SONNET_MODEL", "glm-4.7"),
    "ANTHROPIC_DEFAULT_OPUS_MODEL": ("CCR_OPUS_MODEL", "glm-5.2[1m]"),
    "ANTHROPIC_DEFAULT_FABLE_MODEL": ("CCR_FABLE_MODEL", "glm-5.3"),
    "ANTHROPIC_DEFAULT_HAIKU_MODEL": ("CCR_HAIKU_MODEL", "glm-4.7"),
    "ANTHROPIC_CUSTOM_MODEL_OPTION": ("CCR_FAST_MODEL", "glm-5.3-flash[1m]"),
}
DEFAULT_CCR_BASE_URL = "http://100.68.181.39:3457"
DEFAULT_CLIENT_TOKEN = "test"
DEFAULT_MODEL = "glm-5.3-flash[1m]"


def fail(message: str) -> "NoReturn":
    print(f"Error: {message}", file=sys.stderr)
    raise SystemExit(1)


def validate_base_url(value: str) -> str:
    value = value.rstrip("/")
    try:
        parts = urlsplit(value)
        valid_port = parts.port is None or 1 <= parts.port <= 65535
    except ValueError:
        valid_port = False
        parts = urlsplit("")
    if (
        parts.scheme not in {"http", "https"}
        or not parts.hostname
        or not valid_port
        or parts.username is not None
        or parts.password is not None
        or parts.query
        or parts.fragment
    ):
        fail("CCR URL must be an absolute http(s) URL without credentials, query, or fragment.")
    return value


def make_backup(path: Path) -> Path | None:
    if not path.exists():
        return None
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    candidate = path.with_name(f"{path.name}.backup-{stamp}")
    suffix = 1
    while candidate.exists():
        candidate = path.with_name(f"{path.name}.backup-{stamp}-{suffix}")
        suffix += 1
    candidate.write_bytes(path.read_bytes())
    if os.name != "nt":
        os.chmod(candidate, 0o600)
    return candidate


def verify_endpoint(base_url: str, token: str) -> None:
    request = Request(
        f"{base_url}/v1/models",
        headers={"Authorization": f"Bearer {token}"},
        method="GET",
    )
    try:
        with urlopen(request, timeout=5) as response:
            if response.status != 200:
                fail(f"CCR model endpoint returned HTTP {response.status}.")
            payload = json.loads(response.read())
            if not isinstance(payload, dict) or not isinstance(payload.get("data"), list):
                fail("CCR model endpoint returned an unexpected response.")
    except (OSError, URLError, json.JSONDecodeError) as exc:
        fail(
            "CCR endpoint is not reachable. Confirm Tailscale access and run "
            f"setup-host.sh on the CCR host first. ({exc})"
        )


def main() -> None:
    base_url = validate_base_url(os.environ.get("CCR_BASE_URL", DEFAULT_CCR_BASE_URL).strip())
    token = os.environ.get("CCR_CLIENT_TOKEN", DEFAULT_CLIENT_TOKEN).strip()
    if not token:
        fail("CCR client token cannot be empty.")
    verify_endpoint(base_url, token)

    model = os.environ.get("CCR_MODEL", DEFAULT_MODEL).strip() or DEFAULT_MODEL
    model_settings = {
        key: os.environ.get(env_name, default).strip() or default
        for key, (env_name, default) in MODEL_DEFAULTS.items()
    }

    override = os.environ.get("CLAUDE_SETTINGS_PATH", "").strip()
    settings_path = Path(override).expanduser() if override else Path.home() / ".claude" / "settings.json"
    settings_path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    if os.name != "nt":
        os.chmod(settings_path.parent, 0o700)
    if settings_path.is_symlink():
        fail(f"Refusing to replace symlinked settings file: {settings_path}")

    if settings_path.exists():
        try:
            settings = json.loads(settings_path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError) as exc:
            fail(f"Could not read valid JSON from {settings_path}: {exc}")
        if not isinstance(settings, dict):
            fail(f"Expected a JSON object in {settings_path}.")
        original_mode = 0o600
    else:
        settings = {}
        original_mode = 0o600

    env = settings.setdefault("env", {})
    if not isinstance(env, dict):
        fail('The existing "env" setting must be a JSON object.')

    backup = make_backup(settings_path)
    env.update(
        {
            "ANTHROPIC_BASE_URL": base_url,
            "ANTHROPIC_AUTH_TOKEN": token,
            **model_settings,
            "ANTHROPIC_DEFAULT_HAIKU_MODEL_NAME": "GLM 4.7",
            "ANTHROPIC_DEFAULT_HAIKU_MODEL_DESCRIPTION": "GLM 4.7 via Claude Code Router",
            "ANTHROPIC_CUSTOM_MODEL_OPTION_NAME": "GLM 5.3 Flash",
            "ANTHROPIC_CUSTOM_MODEL_OPTION_DESCRIPTION": "GLM 5.3 Flash via Claude Code Router",
            "CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY": "1",
        }
    )
    permissions = settings.setdefault("permissions", {})
    if not isinstance(permissions, dict):
        fail('The existing "permissions" setting must be an object.')
    permissions["defaultMode"] = "default"
    permissions["disableAutoMode"] = "disable"
    settings["model"] = model

    fd, temp_name = tempfile.mkstemp(prefix=".settings.json.", dir=settings_path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as handle:
            json.dump(settings, handle, indent=2, ensure_ascii=False)
            handle.write("\n")
        if os.name != "nt":
            os.chmod(temp_name, original_mode)
        os.replace(temp_name, settings_path)
    except Exception:
        try:
            os.unlink(temp_name)
        except OSError:
            pass
        raise

    print(f"Updated Claude Code settings: {settings_path}")
    if backup:
        print(f"Backup saved: {backup}")
    print(f"CCR endpoint: {base_url}")
    print(f"Default model: {model}")
    print("No provider credentials were requested or copied.")


if __name__ == "__main__":
    main()
