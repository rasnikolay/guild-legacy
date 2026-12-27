"""Check a trusted local macOS arm64 export. Both the PCK and dylib execute code."""
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
import tempfile

from engine import GODOT

SCRIPT = Path(__file__).resolve().with_name("packed_cycle.gd")
LIBRARY = "libguild_godot.dylib"


def inputs(app):
    if (app.anchor != "/" or ".." in app.parts or app.name != "Guild Legacy.app"):
        raise SystemExit("Expected an absolute local path to Guild Legacy.app")
    # macOS temp paths commonly start with /var or /tmp, both aliases under /private.
    if app.parts[1] in ("var", "tmp"):
        alias = Path("/") / app.parts[1]
        if alias.resolve(strict=True) == Path("/private") / alias.name:
            app = Path("/private") / app.relative_to("/")

    pack = app / "Contents/Resources/Guild Legacy.pck"
    library = app / "Contents/Frameworks" / LIBRARY
    for path in (pack, library, SCRIPT):
        if path.resolve(strict=True) != path or not path.is_file() or not path.stat().st_size:
            raise SystemExit("Packed cycle: invalid or linked input")

    executable = shutil.which(GODOT)
    if not executable:
        raise SystemExit("Packed cycle: Godot unavailable")
    godot = Path(executable).resolve(strict=True)
    if app in godot.parents or godot.suffix.lower() == ".app":
        raise SystemExit("Packed cycle: expected a separate Godot executable")
    return godot, pack, library


def run(godot, pack, cwd, root, phase):
    env = os.environ.copy()
    for key in ("HOME", "CFFIXED_USER_HOME", "XDG_DATA_HOME", "XDG_CONFIG_HOME",
                "XDG_CACHE_HOME", "TMPDIR", "TMP", "TEMP"):
        env[key] = str(cwd)
    env["GL_CYCLE_ROOT"] = str(root)
    log = cwd / f"{phase}.log"
    args = [godot, "--main-pack", pack, "--headless", "--fixed-fps", "60",
            "--quit-after", "14000", "--log-file", log, "--script", SCRIPT,
            "--", root, phase]
    try:
        result = subprocess.run(args, cwd=cwd, env=env, capture_output=True, timeout=120,
                                text=True, encoding="utf-8", errors="replace")
    except subprocess.TimeoutExpired:
        raise SystemExit(f"Packed cycle {phase}: timed out") from None

    # Godot mirrors console output to the log. Count markers only on the console.
    if log.is_symlink() or not log.is_file():
        raise SystemExit(f"Packed cycle {phase}: invalid log")
    output = result.stdout + "\n" + result.stderr
    for line in output.splitlines():
        if match := re.fullmatch(r"GL_CYCLE_FAIL ([a-z0-9_]{1,48})", line):
            raise SystemExit(f"Packed cycle {phase}: failed at {match[1]}")
    diagnostics = output + "\n" + log.read_text(encoding="utf-8", errors="replace")
    if result.returncode or "ERROR:" in diagnostics or "GL_CYCLE_FAIL" in diagnostics:
        raise SystemExit(f"Packed cycle {phase}: Godot failed (exit {result.returncode})")
    markers = [line for line in result.stdout.splitlines() if "GL_CYCLE_" in line]
    if markers != [f"GL_CYCLE_OK {phase}"] or "GL_CYCLE_" in result.stderr:
        raise SystemExit(f"Packed cycle {phase}: expected one valid result")


def check(app):
    if sys.platform != "darwin" or platform.machine() != "arm64":
        raise SystemExit("Packed cycle requires macOS arm64")
    try:
        godot, pack, library = inputs(app)
        with tempfile.TemporaryDirectory(prefix="gl-packed-") as directory:
            work = Path(directory).resolve(strict=True)
            root = Path(tempfile.mkdtemp(prefix="gl-cycle-", dir=work))
            sentinel = root / ".gl-test"
            sentinel.touch(exist_ok=False)
            cwd = work / "run"
            native = cwd / "native/bin"
            native.mkdir(parents=True)
            shutil.copy2(library, native / LIBRARY)
            run(godot, pack, cwd, root, "play")
            if (root.is_symlink() or not sentinel.is_file()
                    or any(path.is_symlink() for path in work.rglob("*"))):
                raise SystemExit("Packed cycle: unsafe temporary directory")
            run(godot, pack, cwd, root, "reopen")
    except (OSError, RuntimeError):
        raise SystemExit("Packed cycle: check inputs, temporary directory and Godot") from None
    print("GL_CYCLE_OK play")
    print("GL_CYCLE_OK reopen")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit('Usage: python3 -B tools/check_packed_cycle.py "/absolute/path/Guild Legacy.app"')
    check(Path(sys.argv[1]))
