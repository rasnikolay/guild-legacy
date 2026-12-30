"""Сборка испытательной библиотеки и выборочные проверки сцен без запуска кампании."""

import argparse
import hashlib
import tomllib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import tempfile

from native_build import (NativeArtifact, cargo_source, check_dependencies,
                          check_resources, client_lock, digest, sources)

ROOT = Path(__file__).resolve().parents[1]
CLIENT = ROOT / "client"
EXTENSION = "res://native/studio.gdextension"
MARKERS = {
    "pages": "GL_STUDIO_PAGES_OK",
    "interactions": "GL_STUDIO_INPUT_OK",
    "paging": "GL_PAGING_OK",
    "extremes": "GL_STUDIO_EXTREMES_OK",
    "mix": "GL_STUDIO_MIX_OK",
    "actors": "GL_STUDIO_ACTORS_OK",
    "shapes": "GL_SHAPES_OK",
    "second_shapes": "GL_SECOND_SHAPES_OK",
    "outside": "GL_OUTSIDE_OK",
    "team": "GL_STUDIO_TEAM_OK",
    "team_gate": "GL_TEAM_GATE_OK",
    "workshop": "GL_WORKSHOP_OK",
    "squad": "GL_SQUAD_OK",
}


def run(args, timeout=120, env=None):
    process = subprocess.run(
        args, cwd=ROOT, timeout=timeout, env=env, encoding="utf-8", errors="replace",
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )
    if process.returncode:
        raise ValueError(f"{Path(args[0]).name} завершился с кодом {process.returncode}.\n{process.stdout[-1900:]}")
    return process.stdout


def library_name():
    machine = platform.machine().lower()
    if platform.system() == "Darwin" and machine == "arm64":
        return "libguild_studio.dylib"
    if platform.system() == "Windows" and machine in {"amd64", "x86_64"}:
        return "guild_studio.dll"
    raise ValueError("Для пробы предусмотрены macOS arm64 и Windows x64.")


def find_image(messages, expected):
    images = []
    for line in messages.splitlines():
        if not line.startswith("{"):
            continue
        row = json.loads(line)
        if (row.get("reason") == "compiler-artifact" and row["target"]["name"] == "guild_studio"
                and "cdylib" in row["target"]["crate_types"]):
            images.extend(Path(name) for name in row["filenames"] if Path(name).name == expected)
    if len(images) != 1 or not images[0].is_file():
        raise ValueError("Cargo не подтвердил нужную нативную библиотеку.")
    return images[0]


def build_native(*, studio=False):
    """Берём путь из результата сборки, включая пользовательский CARGO_TARGET_DIR."""
    check_dependencies(ROOT)
    inputs = sources(CLIENT)
    check_resources(CLIENT, inputs)
    binary = library_name()
    mode = ["--release", "--features", "engine"] if studio else ["--features", "engine,prototypes"]
    env = os.environ.copy()
    if studio:
        env["CARGO_PROFILE_RELEASE_STRIP"] = "debuginfo"
        env["CARGO_ENCODED_RUSTFLAGS"] = "--remap-path-prefix=" + str(Path.home()) + "=/developer"
    messages = run([
        "cargo", "build", "--manifest-path", "adapter/Cargo.toml",
        "--offline", "--locked", "--jobs", "6", "--message-format", "json-render-diagnostics", *mode,
    ], timeout=900, env=env)
    source, profile, features = cargo_source(messages, ROOT, binary, studio)
    source_digest = digest(source)
    target = CLIENT / "native/bin"
    target.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=target, prefix=".lib-") as directory:
        staged = Path(directory) / binary
        shutil.copy2(source, staged)
        if digest(staged) != source_digest:
            raise ValueError("Подменён результат Cargo.")
        if platform.system() == "Darwin" and studio:
            run(["install_name_tool", "-id", f"@rpath/{binary}", staged])
            run(["codesign", "--force", "--sign", "-", staged])
            run(["codesign", "--verify", "--strict", staged])
        artifact = NativeArtifact(target / binary, platform.machine(), profile, features, digest(staged), inputs)
        os.replace(staged, artifact.path)
    register(CLIENT)
    artifact.verify(CLIENT)
    return artifact


def fingerprint(files):
    return hashlib.sha256(json.dumps(files, sort_keys=True).encode()).hexdigest()


def native_inputs(root):
    """Имена и содержимое локальных входов, в том числе перенесённых bind_basis."""
    adapter = root / "adapter"
    manifest = tomllib.loads((adapter / "Cargo.toml").read_text(encoding="utf-8"))
    packages = {"adapter": adapter}
    for name, spec in manifest["dependencies"].items():
        if isinstance(spec, dict) and "path" in spec:
            packages[name] = (adapter / spec["path"]).resolve()
    files = {}
    for name, folder in packages.items():
        for pattern in ("Cargo.toml", "Cargo.lock", "build.rs", "src/**/*", "README.md",
                        "tests/fixtures/**/*", ".cargo/config*", "rust-toolchain*"):
            for path in folder.glob(pattern):
                if path.is_file():
                    files[name + "/" + path.relative_to(folder).as_posix()] = digest(path)
        # Параметры базовых пакетов наследуются от рабочего пространства.
        if folder.parent.name == "crates":
            for entry in ("Cargo.toml", "Cargo.lock", "rust-toolchain.toml"):
                path = folder.parent.parent / entry
                if path.is_file():
                    files[name + "/workspace/" + entry] = digest(path)
    return fingerprint(files)


def remember(client, artifact, inputs):
    record = dict(machine=artifact.target, profile=artifact.profile,
                  features=sorted(artifact.features), library=artifact.digest,
                  native=inputs, client=fingerprint(artifact.inputs))
    folder = client / ".godot"
    with tempfile.TemporaryDirectory(dir=folder) as temp:
        path = Path(temp) / "workshop.json"
        path.write_text(json.dumps(record), encoding="utf-8")
        os.replace(path, folder / "workshop.json")


def reuse_status(root, client, binary=None):
    # Диагностика локального повтора, не свидетельство сборки этой ревизии.
    try:
        saved = json.loads((client / ".godot/workshop.json").read_text(encoding="utf-8"))
        path = client / "native/bin" / (binary or library_name())
        if not isinstance(saved, dict) or path.is_symlink():
            return "UNVERIFIED"
        if (saved.get("machine") != platform.machine() or saved.get("profile") != "debug"
                or saved.get("features") != ["default", "engine", "prototypes"]
                or saved.get("library") != digest(path)):
            return "LIBRARY_CHANGED"
        if saved.get("native") != native_inputs(root):
            return "RUST_CHANGED"
        if saved.get("client") != fingerprint(sources(client)):
            return "CLIENT_CHANGED"
        return "INPUTS_MATCH"
    except (OSError, ValueError, KeyError):
        return "UNVERIFIED"


def register(directory):
    # Указываем расширение до первого импорта в чистом проекте Godot 4.8.
    registry = directory / ".godot/extension_list.cfg"
    registry.parent.mkdir(exist_ok=True)
    lines = registry.read_text(encoding="utf-8").splitlines() if registry.exists() else []
    if EXTENSION not in lines:
        registry.write_text("\n".join([*lines, EXTENSION, ""]), encoding="utf-8")


def verify_output(output, marker=None):
    lines = output.splitlines()
    if any("ERROR:" in line or "WARNING: ObjectDB instances leaked" in line for line in lines):
        raise ValueError("Godot сообщил об ошибке.\n" + output[-1800:])
    if marker and lines.count(marker) != 1:
        raise ValueError("Нет однозначного результата " + marker)


def isolated_env(home):
    # Команда запускает только сценарии без профилей. Для локальных настроек
    # и журналов всё равно выделяем отдельный каталог на каждый процесс.
    env = os.environ.copy()
    env["HOME"] = env["CFFIXED_USER_HOME"] = str(home)
    if os.name == "nt":
        env["USERPROFILE"] = str(home)
    for var in ["XDG_CACHE_HOME", "XDG_DATA_HOME", "XDG_CONFIG_HOME", "APPDATA", "LOCALAPPDATA"]:
        directory = home / var
        directory.mkdir()
        env[var] = str(directory)
    return env


def verify_scene(godot, test):
    with tempfile.TemporaryDirectory(prefix="gl-workshop-") as temp:
        output = run([godot, "--headless", "--path", CLIENT, "--fixed-fps", "60",
                      "--quit-after", "1500", "--script", f"res://verification/{test}.gd"],
                     timeout=45, env=isolated_env(Path(temp).resolve()))
    verify_output(output, MARKERS[test])
    print(MARKERS[test])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prepare", action="store_true", help="собрать библиотеку и импортировать проект")
    parser.add_argument("tests", nargs="*", metavar="SCENE", help="доступны " + ", ".join(MARKERS))
    options = parser.parse_args()
    if not options.tests and not options.prepare:
        parser.error("Нужен сценарий или --prepare.")
    if any(test not in MARKERS for test in options.tests):
        parser.error("Выберите сцены из перечня в --help.")
    godot = os.environ.get("GODOT", "godot")
    if not run([godot, "--headless", "--version"], 15).strip().startswith("4.8."):
        raise ValueError("Нужен Godot 4.8.")
    with client_lock(CLIENT):
        artifact = None
        if options.prepare:
            inputs = native_inputs(ROOT)
            artifact = build_native()
            verify_output(run([godot, "--headless", "--path", CLIENT, "--import"]))
            artifact = artifact.after_import(CLIENT)
            if inputs != native_inputs(ROOT):
                raise ValueError("Исходники Rust изменились во время подготовки.")
            remember(CLIENT, artifact, inputs)
            print("GL_WORKSHOP_PREPARED")
        else:
            status = reuse_status(ROOT, CLIENT)
            print("GL_WORKSHOP_REUSE_" + status, "Проверка имеющегося комплекта без сборки ревизии.")
        for test in dict.fromkeys(options.tests):
            verify_scene(godot, test)
            if artifact:
                artifact.verify(CLIENT)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.TimeoutExpired) as error:
        raise SystemExit(str(error)) from None
