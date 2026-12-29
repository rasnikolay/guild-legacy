"""Check R01 menu continuation in two Godot processes with the prepared extension."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

from engine import GAME, GODOT, ROOT


def run(root, phase):
    env = os.environ.copy()
    for key in ("HOME", "APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME", "XDG_CONFIG_HOME",
                "XDG_CACHE_HOME", "TMPDIR", "TMP", "TEMP", "GL_OUTING_ROOT"):
        env[key] = root.as_posix()
    args = [GODOT, "--headless", "--fixed-fps", "60", "--path", str(GAME),
            "--log-file", str(root / f"{phase}.log"), "--script", "res://verification/outing.gd",
            "--", root.as_posix(), root.name, phase]
    try:
        result = subprocess.run(args, cwd=ROOT, env=env, capture_output=True, timeout=30,
                                text=True, encoding="utf-8", errors="replace")
    except subprocess.TimeoutExpired:
        raise SystemExit(f"Outing {phase}: timed out") from None
    except OSError:
        raise SystemExit(f"Outing {phase}: could not start Godot") from None

    lines = result.stdout.splitlines()
    for line in lines:
        if match := re.fullmatch(r"GL_OUTING_FAIL ([a-z_]+)", line):
            raise SystemExit(f"Outing {phase}: failed at {match[1]}")
    if result.returncode or "ERROR:" in result.stdout or "ERROR:" in result.stderr:
        raise SystemExit(f"Outing {phase}: Godot failed (exit {result.returncode})")
    records = [line for line in lines if line.startswith("GL_OUTING_OK ")]
    marker = rf"GL_OUTING_OK {phase} ([0-9a-f]{{32}})"
    if len(records) != 1 or not (match := re.fullmatch(marker, records[0])):
        raise SystemExit(f"Outing {phase}: expected one valid result")
    return match[1]


def saves(profiles):
    # Atomic replacement counts as a write even when the payload is identical.
    result = {}
    for path in profiles.glob("*/*.glsave"):
        info = path.stat()
        result[path] = (path.read_bytes(), info.st_ino, info.st_mtime_ns)
    return result


def check():
    try:
        with tempfile.TemporaryDirectory(prefix="gl-outing-") as directory:
            root = Path(directory).resolve()
            profiles = root / "profiles"
            slot = run(root, "depart")
            before = saves(profiles)
            current = json.loads(before[profiles / slot / "current.glsave"][0])["body"]
            previous = json.loads(before[profiles / slot / "previous.glsave"][0])["body"]
            point = current["expedition"]["active"]
            start = previous["expedition"]["active"]
            if (previous["identity"]["revision"] != 2 or current["identity"]["revision"] != 3
                    or previous["identity"]["campaign_id"] != current["identity"]["campaign_id"]
                    or start["encounter"] != 1 or point["encounter"] != 2
                    or start["attempt"] != point["attempt"] or point["completed_steps"] <= 0):
                raise SystemExit("Outing depart: invalid checkpoint")
            if current["experience"] != previous["experience"]:
                raise SystemExit("Outing depart: unexpected experience award")
            if run(root, "restart") != slot:
                raise SystemExit("Outing restart: selected a different campaign")
            if saves(profiles) != before:
                raise SystemExit("Outing restart: save or backup changed")
    except OSError:
        raise SystemExit("Outing: temporary directory or save unavailable") from None
    except (ValueError, KeyError, TypeError):
        raise SystemExit("Outing depart: missing or invalid snapshot") from None
    print("GL_OUTING_OK: menu resumed encounter 2 after restart without another save or reward.")


if __name__ == "__main__":
    if len(sys.argv) != 1:
        raise SystemExit("Outing: only a fresh temporary directory is allowed")
    check()
