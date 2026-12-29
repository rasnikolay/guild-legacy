"""Общие условия для двух вариантов нативной библиотеки Studio."""
import configparser
from contextlib import contextmanager
from dataclasses import dataclass, replace
from fnmatch import fnmatchcase
import hashlib
import json
import os
from pathlib import Path
import re
import struct
import tomllib

ALLOWED = {
    "guild-systems": set(),
    "guild-studio": {"guild-systems", "guild-sdk", "guild-core", "guild-profiles",
                     "serde", "serde_json", "sha2", "tempfile", "godot"},
}


def check_dependencies(root):
    for name, path in zip(ALLOWED, [root / "Cargo.toml", root / "adapter/Cargo.toml"]):
        manifest = tomllib.loads(path.read_text(encoding="utf-8"))
        if manifest["package"]["name"] != name:
            raise ValueError(f"Неверный пакет {name}")
        for section in [manifest, *manifest.get("target", {}).values()]:
            for kind in ("dependencies", "build-dependencies"):
                for alias, spec in section.get(kind, {}).items():
                    dep = spec.get("package", alias) if isinstance(spec, dict) else alias
                    if dep not in ALLOWED[name]:
                        raise ValueError(f"Несогласованная зависимость {name} → {dep}")
    features = manifest["features"]
    if (features.get("default") != [] or features.get("engine") != ["dep:godot"]
            or not manifest["dependencies"]["godot"].get("optional")):
        raise ValueError("Для Studio требуется engine без prototypes по умолчанию.")


@contextmanager
def client_lock(client):
    # Файл остаётся на месте, блокировку снимает ОС в том числе при аварийном выходе.
    folder = client / ".godot"
    folder.mkdir(exist_ok=True)
    with (folder / ".studio-build.lock").open("a+b") as lock:
        try:
            if os.name == "nt":
                import msvcrt
                lock.seek(0)
                msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
            else:
                import fcntl
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError as exc:
            raise ValueError("Клиент уже занят другой сборкой.") from exc
        yield


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def cargo_source(messages, root, binary, studio):
    rows = [json.loads(line) for line in messages.splitlines() if line.startswith("{")]
    if not rows or rows[-1].get("reason") != "build-finished" or rows[-1].get("success") is not True:
        raise ValueError("Нет успешного завершения Cargo.")
    matches = [(row, Path(file)) for row in rows if row.get("reason") == "compiler-artifact"
               for file in row.get("filenames", []) if Path(file).name == binary]
    if len(matches) != 1:
        raise ValueError("Неоднозначный результат Cargo.")
    row, path = matches[0]
    profile = "release" if studio else "debug"
    features = frozenset(["default", "engine"] + ([] if studio else ["prototypes"]))
    target = row.get("target", {})
    info = row.get("profile", {})
    if (Path(row.get("manifest_path", "")).resolve() != (root / "adapter/Cargo.toml").resolve()
            or target.get("name") != "guild_studio" or "cdylib" not in target.get("crate_types", [])
            or set(row.get("features", [])) != features or info.get("test") is not False
            or info.get("opt_level") != ("3" if studio else "0")
            or path.parent.name != profile or not path.is_file() or path.is_symlink()):
        raise ValueError("Неверная цель Cargo, профиль или набор возможностей.")
    return path, profile, features


def sources(client):
    files = {}
    for base, directories, names in os.walk(client):
        parent = Path(base).relative_to(client)
        directories[:] = [d for d in directories if parent / d not in
                          (Path(".godot"), Path("native/bin"))]
        for name in names:
            rel = parent / name
            if rel.suffix not in {".log", ".uid"} and name != ".DS_Store":
                files[rel.as_posix()] = digest(client / rel)
    return files


REFERENCE = re.compile(r"""(?:\bpreload\(\s*|\bpath\s*=\s*)["']([^"']+)["']""")


def check_resources(client, files):
    config = configparser.ConfigParser(interpolation=None, delimiters=("=",))
    config.read(client / "export_presets.cfg", encoding="utf-8")
    presets = []
    for name in ('"macOS"', '"Windows Desktop"'):
        found = [s for s in config.sections() if config[s].get("name") == name]
        if len(found) != 1 or config[found[0]].get("export_filter") != '"all_resources"':
            raise ValueError("Нужны оба профиля экспорта всех ресурсов.")
        masks = config[found[0]].get("exclude_filter", "").strip('"').split(",")
        presets.append({p for p in files if not any(fnmatchcase(p, m.strip()) for m in masks)})
    if presets[0] != presets[1]:
        raise ValueError("Состав ресурсов разных платформ не совпадает.")
    for name in presets[0]:
        path = client / name
        if path.suffix not in {".gd", ".tscn", ".tres"}:
            continue
        for ref in REFERENCE.findall(path.read_text(encoding="utf-8")):
            if ref.startswith("res://"):
                target = ref[6:]
            else:
                target = os.path.normpath(Path(name).parent / ref).replace("\\", "/")
            if target not in presets[0]:
                raise ValueError(f"В комплекте нет обязательного ресурса {target}.")


IMPORTERS = {
    ".svg": "texture", ".png": "texture", ".jpg": "texture", ".webp": "texture",
    ".ogg": "oggvorbisstr", ".wav": "wav",
}


def generated_pair(client, name, inputs):
    source = name.removesuffix(".import")
    importer = IMPORTERS.get(Path(source).suffix.lower())
    path = client / name
    if name == source or source not in inputs or not importer or path.is_symlink():
        return False
    lines = path.read_text(encoding="utf-8").splitlines()
    return ([line for line in lines if line.startswith("source_file=")] == [f'source_file="res://{source}"']
            and [line for line in lines if line.startswith("importer=")] == [f'importer="{importer}"'])


@dataclass(frozen=True)
class NativeArtifact:
    path: Path
    target: str
    profile: str
    features: frozenset
    digest: str
    inputs: dict

    def _checked_sources(self, client):
        if self.path.is_symlink() or digest(self.path) != self.digest:
            raise ValueError("Подменена подготовленная библиотека.")
        return sources(client)

    def after_import(self, client):
        """Только первый импорт может добавить настройки к прежним ресурсам."""
        files = self._checked_sources(client)
        if (any(files.get(name) != value for name, value in self.inputs.items())
                or not all(generated_pair(client, name, self.inputs)
                           for name in files.keys() - self.inputs.keys())):
            raise ValueError("При импорте изменились исходные файлы клиента.")
        return replace(self, inputs=files)

    def verify(self, client):
        if self._checked_sources(client) != self.inputs:
            raise ValueError("Состав или содержимое клиента изменились.")


def executable_digest(path):
    """Тонкий Mach-O arm64. Допускается только смена подписи в конце __LINKEDIT."""
    data = bytearray(path.read_bytes())
    if len(data) < 32 or struct.unpack_from("<II", data) != (0xfeedfacf, 0x100000c):
        raise ValueError("Ожидалась библиотека arm64.")
    count, total = struct.unpack_from("<II", data, 16)
    pos = 32
    end = pos + total
    signature = None
    link = None
    for _ in range(count):
        if pos + 8 > min(end, len(data)):
            raise ValueError("Повреждён заголовок Mach-O.")
        kind, size = struct.unpack_from("<II", data, pos)
        if size < 8 or pos + size > min(end, len(data)):
            raise ValueError("Повреждена команда Mach-O.")
        if kind == 0x1d and size == 16:
            offset, length = struct.unpack_from("<II", data, pos + 8)
            if signature is not None or not length or offset < end or offset + length != len(data):
                raise ValueError("Неверная область подписи.")
            signature = offset
            struct.pack_into("<I", data, pos + 12, 0)
        if kind == 0x19 and size >= 72 and data[pos+8:pos+24].rstrip(b"\0") == b"__LINKEDIT":
            link = pos
        pos += size
    if pos != end or link is None or signature is None:
        raise ValueError("Нет команды подписи или __LINKEDIT.")
    start, size = struct.unpack_from("<QQ", data, link + 40)
    if start > signature or start + size != len(data):
        raise ValueError("Подпись вне __LINKEDIT.")
    for field in (32, 48):
        struct.pack_into("<Q", data, link + field, 0)
    return hashlib.sha256(data[:signature]).hexdigest()
