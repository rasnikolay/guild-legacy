"""Два явных этапа локального окна. Не вызывается игрой и штатными экспортёрами."""
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import time
import zipfile

from check_workshop import find_image, register, verify_output
from export_macos import verify
from studio_window import (APP, ENGINE, EXE, LIB, NAME, PACK, ROOT, T, END,
                           checked, copy_tree, digest, fresh, require)

WORK = T / "mac/sandbox"
CLIENT = WORK / "run/client"
BUILT = WORK / (NAME + ".app")
NATIVE = Path("native/bin") / Path(LIB).name
STAMP = T / "export.json"


def native(sha):
    """Только подготовка готовой библиотеки. Cargo здесь не запускается."""
    messages = checked(T / "cargo.jsonl").read_text(encoding="utf-8")
    rows = [json.loads(line) for line in messages.splitlines() if line.startswith("{")]
    require(rows and rows[-1].get("reason") == "build-finished" and rows[-1].get("success"),
            "Нет успешного завершения Cargo.")
    image = find_image(messages, NATIVE.name)
    require(image.resolve(strict=True) == image == T / "target/release" / NATIVE.name
            and checked(T / "cargo.sha").read_text().strip() == sha,
            "Нужна библиотека текущего снимка.")
    artifacts = [row for row in rows if row.get("reason") == "compiler-artifact"
                 and str(image) in row.get("filenames", [])]
    require(len(artifacts) == 1 and artifacts[0]["manifest_path"] == str(ROOT / "adapter/Cargo.toml")
            and "engine" in artifacts[0]["features"] and "prototypes" not in artifacts[0]["features"]
            and not artifacts[0]["profile"]["test"], "Неверная цель Cargo.")
    folder = fresh(T / "native")
    dest = folder / NATIVE.name
    shutil.copyfile(image, dest)
    tmp = fresh(folder / "tmp")
    for args in [("install_name_tool", "-id", "@rpath/" + dest.name),
                 ("codesign", "--force", "--sign", "-"), ("codesign", "--verify", "--strict")]:
        limit = min(15, END - time.time() - 3)
        require(limit > 0, "Окно завершено.")
        subprocess.run(["/usr/bin/" + args[0], *args[1:], dest], cwd=folder, check=True,
                       stdin=subprocess.DEVNULL, capture_output=True, timeout=limit,
                       env={"HOME": str(folder), "CFFIXED_USER_HOME": str(folder),
                            "TMPDIR": str(tmp), "PATH": "/usr/bin:/bin", "LC_ALL": "C"})
    with (folder / "revision").open("x") as stream:
        stream.write(sha + " " + digest(dest) + "\n")
    print("GL_STUDIO_NATIVE_OK", sha)


def audit(*args, **kwargs):
    # Только три локальные утилиты из export_macos.verify, без поиска по PATH.
    require(args[0] in ("codesign", "otool", "lipo"), "Непредусмотренная команда.")
    limit = min(15, END - time.time() - 3)
    require(limit > 0, "Окно завершено.")
    env = {"HOME": str(WORK), "CFFIXED_USER_HOME": str(WORK), "TMPDIR": str(WORK / "tmp"),
           "PATH": "/usr/bin:/bin", "LC_ALL": "C"}
    return subprocess.run(["/usr/bin/" + args[0], *args[1:]], cwd=WORK, check=True,
                          stdin=subprocess.DEVNULL, env=env, timeout=limit, **kwargs)


def inventory(folder):
    files = {}
    require(folder.resolve(strict=True) == folder, "Ссылка вместо приложения.")
    for path in folder.rglob("*"):
        require(not path.is_symlink(), "Ссылка в поставке.")
        if path.is_dir():
            continue
        name = path.relative_to(folder).as_posix()
        require(path.suffix.lower() not in {".glsave", ".glstudio", ".bin", ".log", ".py",
                                            ".zip", ".key", ".pem", ".p12"}
                and not name.startswith(".") and "\\" not in name, "Лишний файл в поставке.")
        files[name] = digest(path)
    require(all(name in files for name in (EXE, PACK, LIB)), "Неполная сборка.")
    return files


def export(sha, isolated):
    require(not os.path.lexists(STAMP), "Экспорт уже выполнен.")
    fresh(T / "mac")
    runner = isolated(fresh(WORK), 600, project=True)
    source = ROOT / "client"
    require(not os.path.lexists(source / ".godot") and not os.path.lexists(source / "native/bin"),
            "Для импорта нужен чистый клиент.")
    copy_tree(source, CLIENT)
    for path in CLIENT.rglob("*"):
        if path.is_file():
            require(path.suffix.lower() in {".svg", ".gd", ".uid", ".import", ".tscn", ".md",
                    ".wav", ".png", ".gdshader", ".tres", ".godot", ".gdshaderinc",
                    ".gdextension", ".cfg"} or path.name == ".gitignore", "Лишний тип ресурса.")
            with path.open("rb") as stream:
                require(not stream.read(80).startswith(b"version https://git-lfs.github.com/spec"),
                        "Вместо игровых ресурсов остались ссылки LFS.")
    native = checked(T / "native" / NATIVE.name)
    require(checked(T / "native/revision").read_text().strip() == sha + " " + digest(native),
            "Библиотека и ревизия не согласованы.")
    fresh((CLIENT / NATIVE).parent)
    shutil.copyfile(native, CLIENT / NATIVE)
    register(CLIENT)
    templates = WORK / "Library/Application Support/Godot/export_templates/4.8.stable"
    templates.mkdir(parents=True)
    shutil.copyfile(checked(T / "template/macos.zip"), templates / "macos.zip")
    version = runner([ENGINE, "--headless", "--version"], timeout=15).stdout.strip()
    require(version == "4.8.stable.official.6b1d9928d", "Неверная версия движка.")
    for phase, options in [("import", ["--import"]),
                           ("export", ["--export-release", "macOS", BUILT])]:
        log = WORK / (phase + ".log")
        output = runner([ENGINE, "--headless", "--log-file", log, "--path", CLIENT, *options],
                        timeout=300)
        verify_output(output.stdout + "\n" + checked(log).read_text(encoding="utf-8"))
    require(digest(CLIENT / NATIVE) == digest(native), "Подмена библиотеки проекта.")
    files = inventory(BUILT)
    require(files[LIB] == digest(native), "Экспорт изменил библиотеку, требуется сверка.")
    verify(BUILT, run=audit)
    with STAMP.open("x") as stream:
        json.dump({"revision": sha, "native": digest(native), "files": files}, stream)
    print("GL_STUDIO_ISOLATED_EXPORT_OK", sha)


def seal(sha, app_hashes):
    record = json.loads(checked(STAMP).read_bytes())
    files = inventory(BUILT)
    require(record == {"revision": sha, "native": digest(CLIENT / NATIVE), "files": files},
            "После выпуска изменились исходные данные.")
    require(not os.path.lexists(APP.parent), "Распаковка уже существует.")
    output = Path(os.environ["STUDIO_OUT"])
    require(output.is_absolute() and output.name == "GuildLegacy-local-20261228-080050"
            and output.parent.resolve(strict=True) == output.parent and not output.is_relative_to(T),
            "Нужен новый отдельный каталог результатов.")
    fresh(output)
    archive = output / f"GuildLegacy-Studio-local-{sha[:12]}-macos-arm64.zip"
    with zipfile.ZipFile(archive, "x", zipfile.ZIP_DEFLATED, compresslevel=6) as package:
        for name in sorted(files):
            require(time.time() < END - 5, "Окно завершено.")
            package.write(BUILT / name, APP.name + "/" + name)
    fresh(APP.parent)
    fresh(APP)
    with zipfile.ZipFile(archive) as package:
        require(sorted(package.namelist()) == sorted(APP.name + "/" + n for n in files),
                "Лишние, пропущенные или повторные файлы в ZIP.")
        for name, expected in files.items():
            require(time.time() < END - 5, "Окно завершено.")
            path = APP / name
            path.parent.mkdir(parents=True, exist_ok=True)
            entry = package.getinfo(APP.name + "/" + name)
            mode = entry.external_attr >> 16
            require(stat.S_ISREG(mode), "В архиве ожидаются обычные файлы.")
            with package.open(entry) as src, path.open("xb") as dst:
                shutil.copyfileobj(src, dst)  # Чтение до конца проверяет и CRC.
            path.chmod(mode & 0o755)
            require(digest(path) == expected, "Файл изменился в архиве.")
    verify(APP, run=audit)
    manifest = {"revision": sha, "sha256": digest(archive), "components": app_hashes(APP),
                "staged_native": record["native"]}
    with archive.with_suffix(".zip.sha256").open("x") as stream:
        stream.write(manifest["sha256"] + "  " + archive.name + "\n")
    for path in (archive.with_suffix(".json"), T / "verified.json"):
        with path.open("x") as stream:
            json.dump(manifest, stream, indent=2)
    print("GL_STUDIO_ARCHIVE_OK", sha, manifest["sha256"])


def run(case, sha, isolated, app_hashes):
    if case == "native":
        native(sha)
    elif case == "export":
        export(sha, isolated)
    elif case == "seal":
        seal(sha, app_hashes)
