"""Check transfer and restart with the prepared GuildProfiles extension."""
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

from engine import GAME, GODOT, ROOT

PREFIX = "GL_PROFILES "


def run(root, phase):
    # Keep engine output and both profile roots inside the same disposable directory.
    env = os.environ.copy()
    for key in ("HOME", "APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME", "XDG_CONFIG_HOME",
                "XDG_CACHE_HOME", "GL_PROFILES_ROOT"):
        env[key] = root.as_posix()
    args = [GODOT, "--headless", "--path", str(GAME), "--log-file", str(root / f"{phase}.log"),
            "--script", "res://verification/profiles.gd", "--", root.as_posix(), root.name, phase]
    try:
        result = subprocess.run(args, cwd=ROOT, env=env, capture_output=True, timeout=30,
                                text=True, encoding="utf-8", errors="replace")
    except subprocess.TimeoutExpired:
        raise SystemExit(f"GuildProfiles {phase}: timed out") from None
    except OSError:
        raise SystemExit(f"GuildProfiles {phase}: could not start Godot") from None

    lines = result.stdout.splitlines()
    for line in lines:
        if match := re.fullmatch(r"GL_PROFILES_FAIL ([a-z_]+)", line):
            raise SystemExit(f"GuildProfiles {phase}: failed at {match[1]}")
    if result.returncode or "ERROR:" in result.stdout or "ERROR:" in result.stderr:
        raise SystemExit(f"GuildProfiles {phase}: Godot failed (exit {result.returncode})")
    records = [line.removeprefix(PREFIX) for line in lines if line.startswith(PREFIX)]
    if len(records) != 1:
        raise SystemExit(f"GuildProfiles {phase}: expected one result")
    try:
        states = json.loads(records[0])
    except json.JSONDecodeError:
        raise SystemExit(f"GuildProfiles {phase}: invalid result") from None
    if not isinstance(states, dict) or set(states) != {"source", "destination"}:
        raise SystemExit(f"GuildProfiles {phase}: incomplete result")
    return states


def check():
    try:
        with tempfile.TemporaryDirectory(prefix="gl-profiles-") as directory:
            root = Path(directory).resolve()
            before = run(root, "transfer")
            after = run(root, "restart")
    except OSError:
        raise SystemExit("GuildProfiles: temporary directory unavailable") from None
    if before["source"] != after["source"]:
        raise SystemExit("GuildProfiles: transfer changed the source")
    if before["destination"] != after["destination"]:
        raise SystemExit("GuildProfiles: selection or progress changed on restart")
    print("GuildProfiles: transfer, cancellation, stale commands and restart OK.")


if __name__ == "__main__":
    check()
