"""Настройка трёх локальных зависимостей при переносе исходников стенда."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import tempfile
import tomllib

ROOT = Path(__file__).resolve().parents[1]
ADAPTER = ROOT / "adapter" / "Cargo.toml"
CRATES = ("guild-core", "guild-sdk", "guild-profiles")


def data(path):
    with path.open("rb") as stream:
        return tomllib.load(stream)


def relative(directory, parent):
    try:
        return Path(os.path.relpath(directory, parent)).as_posix()
    except ValueError:  # разные диски на Windows
        return directory.resolve(strict=True).as_posix()


def bind(adapter, root, *, write=False):
    """Переносим только ссылки на известные пакеты. Не трогаем дерево R01."""
    root = root.resolve(strict=True)
    workspace = data(root / "Cargo.toml")["workspace"]
    if str(workspace["package"]["rust-version"]) != "1.100":
        raise ValueError("Проверьте требуемую версию Rust для исходников R01.")
    if adapter.is_symlink() or not adapter.is_file():
        raise ValueError("Нужен обычный файл манифеста студии.")
    original = adapter.read_bytes()
    source = original.decode("utf-8")
    expected = tomllib.loads(source)
    if expected["package"]["name"] != "guild-studio":
        raise ValueError("Указан чужой манифест.")
    for name in CRATES:
        folder = root / "crates" / name.removeprefix("guild-")
        info = data(folder / "Cargo.toml")["package"]
        if info["name"] != name or not (folder / "src/lib.rs").is_file():
            raise ValueError(f"В рабочей копии не найден исходный пакет {name}.")
        spec = expected["dependencies"][name]
        if set(spec) != {"path"}:
            raise ValueError(f"Зависимость {name} имеет другие настройки.")
        spec["path"] = relative(folder, adapter.parent)
        # Не перезаписываем добавленные вручную поля и комментарии.
        pattern = rf'(?m)^({name}[ \t]*=[ \t]*\{{[ \t]*path[ \t]*=[ \t]*)"(?:[^"\\]|\\.)*"([ \t]*\}}[ \t]*(?:#[^\n]*)?\r?)$'
        source, count = re.subn(
            pattern, lambda m: m[1] + json.dumps(spec["path"], ensure_ascii=False) + m[2], source
        )
        if count != 1:
            raise ValueError(f"Не удалось однозначно определить строку {name}.")
    if tomllib.loads(source) != expected:
        raise ValueError("При смене путей затронуты дополнительные поля.")
    if source.encode() == original:
        return False
    if not write:
        raise ValueError("Пути отличаются. Передайте --write для привязки копии стенда.")
    with tempfile.TemporaryDirectory(dir=adapter.parent, prefix=".bind-") as directory:
        staged = Path(directory) / "Cargo.toml"
        staged.write_bytes(source.encode())
        shutil.copymode(adapter, staged)
        if adapter.is_symlink() or adapter.read_bytes() != original:
            raise ValueError("Файл изменился параллельно. Привязка отменена.")
        os.replace(staged, adapter)
    return True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("r01", type=Path, help="рабочая папка R01 с Cargo.toml и crates")
    parser.add_argument("--write", action="store_true", help="обновить только adapter/Cargo.toml")
    args = parser.parse_args()
    try:
        changed = bind(ADAPTER, args.r01, write=args.write)
    except (OSError, KeyError, ValueError, UnicodeError) as err:
        raise SystemExit(f"Привязка не выполнена. {err}") from None
    print("GL_BASIS_OK", "обновлено" if changed else "без изменений")


if __name__ == "__main__":
    main()
