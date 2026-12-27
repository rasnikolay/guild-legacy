"""Recover a backup through the main menu, then verify the selection in a fresh Godot process."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

from engine import GAME, GODOT, ROOT

FIXTURE = ROOT / "crates/profiles/tests/fixtures/v1.json"
SOURCE = f"{1:032x}"


def run(root, phase):
    env = os.environ.copy()
    for key in ("HOME", "USERPROFILE", "APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME",
                "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "TMPDIR", "TMP", "TEMP", "GL_RECOVERY_ROOT"):
        env[key] = root.as_posix()
    args = [GODOT, "--headless", "--path", str(GAME), "--log-file", str(root / f"{phase}.log"),
            "--script", "res://verification/recovery.gd", "--", root.as_posix(), root.name, phase]
    try:
        result = subprocess.run(args, cwd=ROOT, env=env, capture_output=True, timeout=30,
                                text=True, encoding="utf-8", errors="replace")
    except subprocess.TimeoutExpired:
        raise SystemExit(f"Recovery {phase}: timed out") from None
    except OSError:
        raise SystemExit(f"Recovery {phase}: could not start Godot") from None
    lines = result.stdout.splitlines()
    for line in lines:
        if match := re.fullmatch(r"GL_RECOVERY_FAIL ([a-z_]+)", line):
            raise SystemExit(f"Recovery {phase}: failed at {match[1]}")
    if result.returncode or "ERROR:" in result.stdout or "ERROR:" in result.stderr:
        raise SystemExit(f"Recovery {phase}: Godot failed (exit {result.returncode})")
    records = [line for line in lines if line.startswith("GL_RECOVERY_")]
    marker = rf"GL_RECOVERY_OK {phase} ([0-9a-f]{{32}})"
    if len(records) != 1 or not (match := re.fullmatch(marker, records[0])):
        raise SystemExit(f"Recovery {phase}: expected one valid result")
    return match[1]


def snapshot(path):
    # Detect replacement even if the new payload is byte-for-byte identical.
    if path.is_symlink() or path.parent.is_symlink() or not path.is_file():
        raise SystemExit("Recovery: expected an isolated regular save file")
    info = path.stat()
    return path.read_bytes(), info.st_ino, info.st_mtime_ns


def check_files(profiles, original, slot, damaged=None):
    backup = profiles / SOURCE / "previous.glsave"
    current = profiles / slot / "current.glsave"
    expected = {backup, current}
    if damaged is not None:
        broken = current.with_name("previous.glsave")
        if snapshot(broken) != damaged:
            raise SystemExit("Recovery: failed preview changed the damaged file")
        expected.add(broken)
    if slot == SOURCE or set(profiles.glob("*/*.glsave")) != expected:
        raise SystemExit("Recovery: expected only the original backup and one separate copy")
    if snapshot(backup) != original:
        raise SystemExit("Recovery: source backup changed")
    if (profiles / "current-slot").read_bytes() != slot.encode("ascii"):
        raise SystemExit("Recovery: active copy was not selected on disk")
    return snapshot(current)


def check():
    try:
        with tempfile.TemporaryDirectory(prefix="gl-recovery-") as directory:
            root = Path(directory).resolve()
            profiles = root / "profiles"
            backup = profiles / SOURCE / "previous.glsave"
            backup.parent.mkdir(parents=True)
            backup.write_bytes(FIXTURE.read_bytes())
            original = snapshot(backup)

            slot = run(root, "recover")
            copy = check_files(profiles, original, slot)
            saved = json.loads(copy[0])
            if (saved["format"] != 3 or saved["body"]["identity"] != json.loads(original[0])["body"]
                    or saved["body"]["experience"] != 0):
                raise SystemExit("Recovery: copy lost campaign identity, revision or progress")

            if run(root, "restart") != slot:
                raise SystemExit("Recovery: restart selected a different campaign")
            if check_files(profiles, original, slot) != copy:
                raise SystemExit("Recovery: restart rewrote the copy")

            if run(root, "missing") != slot or check_files(profiles, original, slot) != copy:
                raise SystemExit("Recovery: missing backup changed the active copy")
            broken = profiles / slot / "previous.glsave"
            with broken.open("xb") as stream:
                stream.write(b"truncated")
            damaged = snapshot(broken)
            if run(root, "damaged") != slot or check_files(profiles, original, slot, damaged) != copy:
                raise SystemExit("Recovery: damaged backup changed the active copy")
        with tempfile.TemporaryDirectory(prefix="gl-recovery-") as directory:
            root = Path(directory).resolve()
            profiles = root / "profiles"
            backup = profiles / SOURCE / "previous.glsave"
            backup.parent.mkdir(parents=True)
            backup.write_bytes(FIXTURE.read_bytes())
            original = snapshot(backup)
            slot = run(root, "selection")
            check_files(profiles, original, slot)
    except OSError:
        raise SystemExit("Recovery: fixture, temporary directory or save unavailable") from None
    except (ValueError, KeyError, TypeError):
        raise SystemExit("Recovery: invalid snapshot") from None
    print("GL_RECOVERY_OK: cancel, copy, restart, failed selection, missing and damaged backups verified.")


if __name__ == "__main__":
    if len(sys.argv) != 1:
        raise SystemExit("Recovery: only a fresh temporary directory is allowed")
    check()
