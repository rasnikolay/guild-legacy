"""Check Home layout in a trusted local Godot export. The PCK contains executable code."""
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

from engine import GODOT

SCRIPT = Path(__file__).resolve().with_name("packed_ui.gd")
PROJECT = 'config_version=5\n[application]\nconfig/name="GLPackedUI"\n'


def check(pack):
    if (not pack.is_absolute() or pack.as_posix().startswith("//")
            or pack.suffix.lower() != ".pck" or not pack.is_file()):
        raise SystemExit("Expected an absolute path to a trusted local .pck file")

    try:
        with tempfile.TemporaryDirectory(prefix="gl-packed-ui-") as directory:
            root = Path(directory).resolve()
            (root / "project.godot").write_text(PROJECT, encoding="utf-8")
            env = os.environ.copy()
            for key in ("HOME", "APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME",
                        "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "TMPDIR", "TMP", "TEMP"):
                env[key] = str(root)
            result = subprocess.run(
                [GODOT, "--headless", "--path", str(root), "--script", str(SCRIPT),
                 "--", pack.as_posix()],
                cwd=root, env=env, capture_output=True, timeout=30,
                text=True, encoding="utf-8", errors="replace",
            )
    except subprocess.TimeoutExpired:
        raise SystemExit("Packed UI: Godot timed out") from None
    except OSError:
        raise SystemExit("Packed UI: temporary project or Godot unavailable") from None

    lines = result.stdout.splitlines()
    for line in lines:
        if match := re.fullmatch(r"GL_PACKED_UI_FAIL (\d+x\d+ [a-z_]+)", line):
            raise SystemExit(f"Packed UI: failed at {match[1]}")
    if result.returncode or "ERROR:" in result.stdout or "ERROR:" in result.stderr:
        raise SystemExit(f"Packed UI: Godot failed (exit {result.returncode})")
    if lines.count("GL_PACKED_UI_OK") != 1:
        raise SystemExit("Packed UI: expected one success marker")
    print("GL_PACKED_UI_OK")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 -B tools/check_packed_ui.py /absolute/path/to/trusted.pck")
    check(Path(sys.argv[1]))
