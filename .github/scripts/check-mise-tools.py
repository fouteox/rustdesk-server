"""Refuse a mise.toml that does more than pin versions, and an incomplete lock.

The job that signs the image installs its tools from .github/mise.toml: no
hook, environment or tool option may slip into it.
"""

import re
import sys
import tomllib
from pathlib import Path

GITHUB = Path(__file__).resolve().parents[1]
PLATFORMS = ["macos-arm64", "linux-x64", "linux-arm64"]
SETTINGS = {"lockfile": True, "lockfile_platforms": PLATFORMS, "locked_verify_provenance": True}

config = tomllib.loads((GITHUB / "mise.toml").read_text())
lock = tomllib.loads((GITHUB / "mise.lock").read_text())
tools = config.get("tools", {})
locked = lock.get("tools", {})
errors = []

if sorted(config) != ["min_version", "settings", "tool_config", "tools"]:
    errors.append(f"mise.toml may only hold min_version, tools, settings and tool_config: {sorted(config)}")
if config.get("settings") != SETTINGS:
    errors.append(f"mise.toml must keep the settings {SETTINGS}")
if config.get("tool_config") != {"locked": True}:
    errors.append("mise.toml must keep tool_config.locked = true, and nothing else")
if sorted(locked) != sorted(tools):
    errors.append(f"mise.lock locks {sorted(locked)}, mise.toml declares {sorted(tools)}")

for name, version in tools.items():
    if not isinstance(version, str) or not re.fullmatch(r"\d+\.\d+\.\d+", version):
        errors.append(f"{name}: an exact version, without tool options")
        continue
    entries = locked.get(name, [])
    if len(entries) != 1 or entries[0].get("version") != version:
        errors.append(f"{name}: mise.lock must lock exactly {version}")
        continue
    for platform in PLATFORMS:
        checksum = entries[0].get(f"platforms.{platform}", {}).get("checksum", "")
        if not re.fullmatch(r"sha256:[0-9a-f]{64}", checksum):
            errors.append(f"{name}: no SHA-256 checksum for {platform}")

for error in errors:
    print(f"::error::{error}")
sys.exit(1 if errors else 0)
