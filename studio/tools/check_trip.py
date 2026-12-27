"""Из корня пакета запустите python3 tools/check_trip.py (Windows — py -3 tools/check_trip.py).
Нужны Python 3.11+, Rust 1.100 и локальные зависимости Cargo. Для проверки на
двух системах отдельно выполните шаги из adapter/examples/party_trip.md.
"""

import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
from typing import NamedTuple

ROOT = Path(__file__).resolve().parents[1]
MAX_BYTES = 1024 * 1024  # guild_profiles::MAX_BYTES
MARKERS = {
    "outgoing": b"GL_TRIP_OUTGOING_OK",
    "stopover": b"GL_TRIP_STOPOVER_OK",
    "returning": b"GL_TRIP_RETURNING_OK",
}


def run(args, cwd, env, timeout, stage):
    try:
        result = subprocess.run(
            args, cwd=cwd, env=env, stdin=subprocess.DEVNULL,
            capture_output=True, timeout=timeout, shell=False,
        )
    except subprocess.TimeoutExpired:
        raise ValueError(f"{stage} — превышено время ожидания.") from None
    except OSError:
        raise ValueError(f"{stage} — не удалось запустить процесс.") from None
    if result.returncode:
        raise ValueError(f"{stage} — код выхода {result.returncode}.")
    return result


def find_example(messages, target_dir):
    paths = []
    finished = False
    for line in messages.splitlines():
        try:
            row = json.loads(line)
        except ValueError:
            raise ValueError("Cargo вернул некорректное сообщение.") from None
        if not isinstance(row, dict) or finished:
            raise ValueError("Неожиданный ответ Cargo.")
        if row.get("reason") == "build-finished":
            if row.get("success") is not True:
                raise ValueError("Сборка примера не завершилась успешно.")
            finished = True
        if row.get("reason") != "compiler-artifact":
            continue
        target = row.get("target")
        if (isinstance(target, dict) and target.get("name") == "party_trip"
                and target.get("kind") == ["example"]):
            paths.append(row.get("executable"))
    if not finished or len(paths) != 1 or not isinstance(paths[0], str):
        raise ValueError("Cargo не подтвердил единственный исполняемый пример.")
    path = Path(paths[0])
    name = "party_trip.exe" if os.name == "nt" else "party_trip"
    if (not path.is_absolute() or path.name != name or ".." in path.parts
            or not path.is_relative_to(target_dir) or path.is_symlink()
            or not path.is_file() or not path.resolve(strict=True).is_relative_to(target_dir)):
        raise ValueError("Проверьте путь исполняемого примера в каталоге сборки.")
    return path


def build(target_dir):
    # Отдельный target исключает подмену результата параллельной сборкой.
    result = run([
        "cargo", "build", "--locked", "--offline", "--features", "prototypes",
        "--manifest-path", "adapter/Cargo.toml", "--example", "party_trip",
        "--message-format", "json-render-diagnostics",
    ], ROOT, dict(os.environ, CARGO_TARGET_DIR=str(target_dir)), 900, "Сборка Cargo")
    return find_example(result.stdout, target_dir)


def step(binary, stage, source, *extra):
    folder = source.parent
    env = {key: os.environ[key] for key in ("PATH", "SystemRoot", "WINDIR") if key in os.environ}
    for key in ("HOME", "CFFIXED_USER_HOME", "USERPROFILE", "APPDATA", "LOCALAPPDATA",
                "TMP", "TEMP", "TMPDIR"):
        env[key] = str(folder)
    result = run([binary, stage, source, *extra], folder, env, 30, stage)
    marker = MARKERS[stage]
    if not marker.strip() or result.stdout.splitlines() != [marker] or result.stderr:
        raise ValueError(f"{stage} — нет однозначного подтверждения этапа.")


class Snapshot(NamedTuple):
    inode: int
    modified: int
    data: bytes


def snapshot(path):
    info = path.lstat()
    if (not stat.S_ISREG(info.st_mode) or info.st_nlink != 1
            or not 0 < info.st_size <= MAX_BYTES or path.resolve(strict=True) != path):
        raise ValueError("Ожидался обычный непустой файл контрольного переноса.")
    return Snapshot(info.st_ino, info.st_mtime_ns, path.read_bytes())


def deliver(source, destination):
    with destination.open("xb") as stream:
        stream.write(source.data)
    received = snapshot(destination)
    if received.data != source.data:
        raise ValueError("Копия отличается от отправленного файла.")
    return received


def verify(files, stage):
    for path, expected in files.items():
        if snapshot(path) != expected:
            raise ValueError(f"{stage} — изменился ранее созданный файл.")


def trip(binary, directory):
    home = directory / "home"
    away = directory / "away"
    home.mkdir(parents=True)
    away.mkdir()
    original = home / "start.glstudio"
    copy = away / original.name
    export = away / "back.glparty"
    returned = home / export.name

    step(binary, "outgoing", original)
    files = {original: snapshot(original)}
    files[copy] = deliver(files[original], copy)

    step(binary, "stopover", copy, export)
    verify(files, "stopover")
    files[export] = snapshot(export)
    files[returned] = deliver(files[export], returned)

    for _ in range(2):
        step(binary, "returning", original, returned)
        verify(files, "returning")
    return files[original].data, files[export].data


def main():
    if len(sys.argv) != 1:
        raise ValueError("Запустите проверку без аргументов и путей.")
    with tempfile.TemporaryDirectory(prefix="gl-trip-") as temp:
        root = Path(temp).resolve(strict=True)
        binary = build(root / "target")
        first = trip(binary, root / "first")
        if trip(binary, root / "repeat") != first:
            raise ValueError("Повторный перенос дал другие файлы.")
    print("Проверено на одном компьютере. Перенос между macOS и Windows требует двух машин.")
    print("GL_TRIP_OK")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    try:
        main()
    except ValueError as error:
        raise SystemExit(str(error)) from None
    except OSError:
        raise SystemExit("Не удалось проверить файлы во временной папке.") from None
