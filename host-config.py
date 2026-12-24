#!/usr/bin/env python3
"""Add or remove a single remote Tailscale client from the host gateway."""

import ipaddress
import json
import os
import sys
import tempfile
from pathlib import Path


CONFIG_PATH = Path.home() / ".config" / "claude-code-ccr-client-setup" / "gateway.json"
TAILSCALE_V4 = ipaddress.ip_network("100.64.0.0/10")


def fail(message):
    print(f"Error: {message}", file=sys.stderr)
    raise SystemExit(1)


def main():
    if len(sys.argv) != 4 or sys.argv[1] not in {"add", "remove"}:
        fail("usage: host-config.py add|remove CLIENT_TAILSCALE_IPV4 HOST_TAILSCALE_IPV4")

    action, client_text, host_text = sys.argv[1:]
    try:
        client_ip = ipaddress.ip_address(client_text)
        host_ip = ipaddress.ip_address(host_text)
    except ValueError:
        fail("Both addresses must be valid IP addresses.")
    if client_ip.version != 4 or client_ip not in TAILSCALE_V4:
        fail("Client address must be a Tailscale IPv4 address in 100.64.0.0/10.")
    if host_ip.version != 4 or host_ip not in TAILSCALE_V4:
        fail("Host address must be a Tailscale IPv4 address in 100.64.0.0/10.")

    CONFIG_PATH.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    os.chmod(CONFIG_PATH.parent, 0o700)
    if CONFIG_PATH.exists():
        try:
            config = json.loads(CONFIG_PATH.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError) as exc:
            fail(f"Could not read gateway config: {exc}")
    else:
        config = {}

    allowed = set(config.get("allowed_client_ips", []))
    if action == "add":
        allowed.add(str(client_ip))
    else:
        allowed.discard(str(client_ip))
    config.update(
        {
            "bind_ip": str(host_ip),
            "port": 3457,
            "upstream_host": "127.0.0.1",
            "upstream_port": 3456,
            "allowed_client_ips": sorted(allowed),
        }
    )

    fd, temp_name = tempfile.mkstemp(prefix=".gateway.", dir=CONFIG_PATH.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as handle:
            json.dump(config, handle, indent=2)
            handle.write("\n")
        os.chmod(temp_name, 0o600)
        os.replace(temp_name, CONFIG_PATH)
    except Exception:
        try:
            os.unlink(temp_name)
        except OSError:
            pass
        raise

    verb = "Allowed" if action == "add" else "Removed"
    print(f"{verb} client Tailscale IP {client_ip}.")
    print(f"Allowed clients: {', '.join(config['allowed_client_ips']) or '(none)'}")
    print(f"Config: {CONFIG_PATH}")


if __name__ == "__main__":
    main()
