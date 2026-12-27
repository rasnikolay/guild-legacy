"""Build the native library on this host and compare the Godot/Rust diagnostic."""
import argparse
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
GAME = ROOT / "game"
GODOT = os.environ.get("GODOT", "godot")
EXTENSION = "res://native/guild.gdextension"


def run(*args, timeout=600):
    # Cargo's stdout carries JSON or the reference trace. Warnings must stay separate.
    diagnostics = subprocess.PIPE if args[0] == "cargo" else subprocess.STDOUT
    result = subprocess.run(args, cwd=ROOT, text=True, encoding="utf-8", errors="replace",
                            stdout=subprocess.PIPE, stderr=diagnostics, timeout=timeout)
    if result.stderr:
        sys.stderr.write(result.stderr)
    if result.returncode:
        raise SystemExit(result.stdout or f"Exit code {result.returncode}: {args[0]}")
    return result.stdout


def prepare():
    host = (sys.platform, platform.machine().lower())
    names = {("darwin", "arm64"): "libguild_godot.dylib",
             ("win32", "amd64"): "guild_godot.dll"}
    if host not in names:
        raise SystemExit(f"Unsupported host {host}. Expected Apple Silicon or Windows x64.")
    binary = names[host]
    output = run("cargo", "build", "--locked", "-p", "guild-godot",
                 "--message-format=json-render-diagnostics")
    artifacts = [json.loads(line) for line in output.splitlines() if line.startswith("{")]
    paths = [Path(f) for event in artifacts if event.get("reason") == "compiler-artifact"
             for f in event["filenames"] if Path(f).name == binary]
    if len(paths) != 1:
        raise SystemExit(f"Expected one native {binary}. Check the Rust host target.")

    dest = GAME / "native" / "bin"
    dest.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=dest) as scratch:
        staged = Path(scratch) / binary
        shutil.copy2(paths[0], staged)
        staged.replace(dest / binary)

    # Work around the first-scan crash in Godot 4.8 without losing other extensions.
    registry = GAME / ".godot" / "extension_list.cfg"
    registry.parent.mkdir(exist_ok=True)
    lines = registry.read_text(encoding="utf-8").splitlines() if registry.exists() else []
    if EXTENSION not in lines:
        registry.write_text("\n".join([*lines, EXTENSION, ""]), encoding="utf-8")
    print(f"Prepared {binary}")


def check():
    version = run(GODOT, "--headless", "--version", timeout=15).strip()
    if not version.startswith("4.8."):
        raise SystemExit(f"Expected Godot 4.8, got {version}")
    base = [GODOT, "--headless", "--path", str(GAME)]
    imported = run(*base, "--import", timeout=120)
    if "ERROR:" in imported:
        raise SystemExit(imported)
    output = run(*base, "--quit-after", "300", "--", "--verify-foundation", timeout=30)
    native = run("cargo", "run", "--quiet", "--locked", "-p", "guild-core",
                 "--example", "probe").strip().splitlines()
    traces = [line for line in output.splitlines() if line.startswith("GL_TRACE ")]
    expected = [f"GL_TRACE {speed} {','.join(native)}" for speed in (1, 2, 4)]
    if len(native) != 8 or traces != expected or "ERROR:" in output:
        raise SystemExit(f"Different or incomplete traces. Rust: {native}\nGodot: {output}")
    print(f"Godot {version}: pause and 8 Rust steps match at 1x, 2x and 4x.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["prepare", "check"])
    options = parser.parse_args()
    prepare()
    if options.action == "check":
        check()
