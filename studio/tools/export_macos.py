"""Локальная сборка пробы на Apple Silicon с нативной библиотекой release."""

import os
from pathlib import Path
import platform
import plistlib
import subprocess
import sys

from check_workshop import CLIENT, build_native, verify_output
from native_build import client_lock, executable_digest

ROOT = Path(__file__).resolve().parents[1]
NAME = "Guild Legacy Studio"
LIBRARY = "libguild_studio.dylib"


def run(*args, **kwargs):
    return subprocess.run(args, cwd=ROOT, check=True, **kwargs)


def export(destination):
    if (platform.system(), platform.machine()) != ("Darwin", "arm64"):
        raise SystemExit("Требуется macOS на Apple Silicon.")
    if not destination.is_absolute():
        raise SystemExit("Укажите абсолютный путь к новой папке сборки.")
    directory = destination.resolve()
    if directory.exists() or directory.is_relative_to(ROOT / "client"):
        raise SystemExit("Нужна новая папка вне проекта Godot.")
    godot = os.environ.get("GODOT","godot")
    version = run(godot, "--version", capture_output=True, text=True).stdout.strip()
    if not version.startswith("4.8."):
        raise SystemExit("Для этой сборки нужен Godot 4.8.")
    with client_lock(CLIENT):
        artifact = build_native(studio=True)
        identity = executable_digest(artifact.path)
        artifact.verify(CLIENT)
        directory.mkdir()
        app = directory / (NAME + ".app")
        for options in [("--import",), ("--export-release", "macOS", app)]:
            result = run(godot, "--headless", "--path", "client", *options,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            verify_output(result.stdout)
            if options == ("--import",):
                artifact = artifact.after_import(CLIENT)
            else:
                artifact.verify(CLIENT)
        if executable_digest(app / "Contents/Frameworks" / LIBRARY) != identity:
            raise ValueError("Библиотека пакета отличается от подготовленной.")
        verify(app)


def verify(app, *, run=run):
    run("codesign", "--verify", "--deep", "--strict", app)
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    for key, expected in {"CFBundleIdentifier": "local.guildlegacy.studio.r02",
                          "CFBundleShortVersionString": "0.2.0", "CFBundleVersion": "4"}.items():
        if info.get(key) != expected:
            raise SystemExit(f"Неверное поле {key}")
    executable = app / "Contents/MacOS" / NAME
    library = app / "Contents/Frameworks" / LIBRARY
    for image in (executable, library):
        run("lipo", image, "-verify_arch", "arm64")
    if run("otool", "-D", library, capture_output=True, text=True).stdout.splitlines()[1:] != [f"@rpath/{LIBRARY}"]:
        raise SystemExit("Проверьте имя библиотеки.")
    if not (app / "Contents/Resources" / (NAME + ".pck")).is_file():
        raise SystemExit("Нет игровых ресурсов.")
    print("GL_STUDIO_EXPORT_OK", app)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("python3 -B tools/export_macos.py /absolute/path/to/new-folder")
    try:
        export(Path(sys.argv[1]))
    except (ValueError, OSError, subprocess.TimeoutExpired) as error:
        raise SystemExit(str(error)) from None
    except subprocess.CalledProcessError as error:
        if error.output:
            print(error.output[-2600:], file=sys.stderr)
        raise SystemExit(f"Сбой команды {error.cmd[0]}, код {error.returncode}") from None
