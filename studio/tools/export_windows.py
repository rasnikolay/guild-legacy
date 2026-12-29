"""Локальный кандидат R02 для Windows x64. Игра не запускается.

Пример в Windows: python -B tools/export_windows.py D:\\Builds\\R02-test
Папка Builds должна существовать, R02-test создаст скрипт.
"""

import argparse
import configparser
import hashlib
import os
from pathlib import Path
import platform
import struct
import subprocess
import sys
import tomllib
import zipfile

from check_workshop import CLIENT, ROOT, build_native, run, verify_output
from native_build import client_lock

NAME = "Guild Legacy Studio"
EXE = NAME + ".exe"
PCK = NAME + ".pck"
DLL = "guild_studio.dll"
ARCHIVE = "GuildLegacyStudio-R02-windows-x64-candidate.zip"
PRESET = "Windows Desktop"
LIMIT = "Запуск игры и загрузка DLL на Windows 10 x64 не проверены."


def check_host():
    if (sys.platform != "win32" or platform.machine().lower() not in {"amd64", "x86_64"}
            or sys.maxsize <= 2**32):
        raise ValueError("Для экспорта нужны Windows x64 и 64-разрядный Python.")


def check_destination(destination):
    if not destination.is_absolute() or destination.drive.startswith("\\\\"):
        raise ValueError("Укажите абсолютный локальный путь к новой папке сборки.")
    directory = destination.resolve()
    if (destination.is_symlink() or directory.exists()
            or directory.is_relative_to(CLIENT.resolve())):
        raise ValueError("Нужна новая папка вне client.")
    return directory


def check_settings():
    # build_native(studio=True) включает engine вместе с настройками по умолчанию.
    with (ROOT / "adapter/Cargo.toml").open("rb") as source:
        features = tomllib.load(source).get("features", {})
    if features.get("default") != [] or features.get("engine") != ["dep:godot"]:
        raise ValueError("Проверьте сборку engine без prototypes в adapter/Cargo.toml.")

    config = configparser.ConfigParser(interpolation=None, delimiters=("=",))
    config.read(CLIENT / "native/studio.gdextension", encoding="utf-8")
    if config.get("libraries", "windows.x86_64", fallback=None) != f'"res://native/bin/{DLL}"':
        raise ValueError("Проверьте путь к DLL для Windows x64 в studio.gdextension.")

    config.clear()
    config.read(CLIENT / "export_presets.cfg", encoding="utf-8")
    presets = [s for s in config.sections() if config[s].get("name") == f'"{PRESET}"']
    if len(presets) != 1 or config[presets[0]].get("platform") != f'"{PRESET}"':
        raise ValueError("Нужен один профиль Windows Desktop.")
    options = presets[0] + ".options"
    if (config.get(options, "binary_format/architecture", fallback=None) != '"x86_64"'
            or config.get(options, "codesign/enable", fallback=None) != "false"):
        raise ValueError("Нужен профиль Windows Desktop x64 с отключённой подписью.")


def check_image(path, *, dll):
    """Проверяем заголовки PE32+ AMD64 и тип файла, не загружая образ."""
    with path.open("rb") as stream:
        dos = stream.read(64)
        if len(dos) != 64 or dos[:2] != b"MZ":
            raise ValueError(f"{path.name} — неверный заголовок DOS.")
        offset = int.from_bytes(dos[60:], "little")
        stream.seek(offset)
        header = stream.read(24)
        if offset < 64 or len(header) != 24 or header[:4] != b"PE\0\0":
            raise ValueError(f"{path.name} — неверный заголовок PE.")
        machine, sections, size, flags = struct.unpack_from("<HH12xHH", header, 4)
        if machine != 0x8664 or stream.read(2) != b"\x0b\x02":
            raise ValueError(f"{path.name} — нужен образ x64 (PE32+).")
        if not flags & 0x0002 or bool(flags & 0x2000) != dll:
            raise ValueError(f"{path.name} — неверный тип EXE или DLL.")
        if not sections or size < 112 or offset + 24 + size + 40 * sections > path.stat().st_size:
            raise ValueError(f"{path.name} — неполный заголовок PE.")


def sha256(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def verify_zip(archive, expected):
    with zipfile.ZipFile(archive) as package:
        names = package.namelist()
        if len(names) != len(expected) or set(names) != set(expected):
            raise ValueError("Неверный состав ZIP или повторяющиеся пути.")
        for name, digest in expected.items():
            # Читаем каждую запись до конца, чтобы zipfile проверил и CRC.
            with package.open(name) as stream:
                if hashlib.file_digest(stream, "sha256").hexdigest() != digest:
                    raise ValueError(f"В ZIP изменился файл {name}.")


def package_release(folder, native_digest, version):
    # Для Windows принимаем только DLL рядом с EXE. Не ищем копии по подпапкам.
    files = [folder / name for name in (EXE, DLL, PCK)]
    if set(folder.iterdir()) != set(files) or any(
        path.is_symlink() or not path.is_file() for path in files
    ):
        raise ValueError("Ожидаются только EXE, guild_studio.dll и PCK в одной папке.")
    check_image(folder / EXE, dll=False)
    check_image(folder / DLL, dll=True)
    if not (folder / PCK).stat().st_size:
        raise ValueError("Пустой PCK.")

    expected = {f"{NAME}/{path.name}": sha256(path) for path in files}
    if expected[f"{NAME}/{DLL}"] != native_digest:
        raise ValueError("Экспортированная DLL отличается от текущей сборки release.")

    archive = folder.parent / ARCHIVE
    pending = archive.with_suffix(".zip.partial")
    with zipfile.ZipFile(pending, "x", zipfile.ZIP_DEFLATED) as package:
        for path in files:
            package.write(path, f"{NAME}/{path.name}")
    verify_zip(pending, expected)
    checksum = f"{sha256(pending)}  {archive.name}\n"
    archive.with_suffix(".zip.sha256").write_text(checksum, encoding="ascii", newline="\n")
    report = (
        f"{NAME} · R02 · локальный кандидат Windows x64 без подписи\n"
        f"Godot {version} · {PRESET} · release · engine без prototypes\n"
        "Проверены заголовки EXE и DLL x64, совпадение DLL со сборкой, "
        "непустой PCK, состав и содержимое ZIP.\n"
        f"{LIMIT}\n\nSHA-256\n{checksum}"
    )
    report += "".join(f"{digest}  {name}\n" for name, digest in expected.items())
    archive.with_suffix(".txt").write_text(report, encoding="utf-8")
    pending.rename(archive)
    return archive


def export(destination):
    check_host()
    with client_lock(CLIENT):
        check_settings()
        directory = check_destination(destination)
        godot = os.environ.get("GODOT") or "godot"
        version = run([godot, "--headless", "--version"], timeout=15).strip()
        if not version.startswith("4.8.") or len(version.splitlines()) != 1:
            raise ValueError("Нужен Godot 4.8.")
        artifact = build_native(studio=True)
        native = CLIENT / "native/bin" / DLL
        check_image(native, dll=True)
        artifact.verify(CLIENT)
        folder = directory / NAME
        directory.mkdir()
        folder.mkdir()
        command = [godot, "--headless", "--path", CLIENT]
        verify_output(run([*command, "--import"], timeout=300))
        artifact = artifact.after_import(CLIENT)
        verify_output(run([*command, "--export-release", PRESET, folder / EXE], timeout=300))
        artifact.verify(CLIENT)
        return package_release(folder, artifact.digest, version)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path, metavar="ПАПКА")
    try:
        print("GL_STUDIO_WINDOWS_CANDIDATE_OK", export(parser.parse_args().destination))
        print(LIMIT)
    except (ValueError, OSError, subprocess.TimeoutExpired, configparser.Error,
            zipfile.BadZipFile) as error:
        # Не переносим сырой журнал компилятора или Godot в отчёт.
        raise SystemExit(str(error).splitlines()[0]) from None
