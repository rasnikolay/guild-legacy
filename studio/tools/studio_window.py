"""Явный запуск одной проверки после сигнала. Из игры и сборки не вызывается."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time
import zipfile

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))
import check_preview as preview
from check_studio_binary import APP, END, NAME, PROFILE, START, T, regular, require

ENGINE = Path("/Applications/Godot.app/Contents/MacOS/Godot")
ROOT = T / "src/studio"
PACK = f"Contents/Resources/{NAME}.pck"
LIB = "Contents/Frameworks/" + preview.LIBRARY
EXE = "Contents/MacOS/" + NAME
PREVIOUS = "f05870adb7554b51e41baa99685c4ef3c0e219c2d20ddcee2a9f82e2bd6cf5a1"
UI = {"bag", "automatic", "party", "repeat_panel", "bag_entry"}
ENTRY_CHECKS = {
    "study_entry": (30, "GL_STUDY_ENTRY"),
    "squad_entry": (50, "GL_SQUAD_ENTRY"),
}
SCENES = UI | set(ENTRY_CHECKS) | {
    "assets", "field_peak", "story", "return_blade", "tempo_entry", "pause_entry", "upgrade",
}
# В отличие от бинарника приложения библиотека теста лежит в cwd/native/bin.
POLICY = PROFILE + """
(allow file-map-executable (literal (param "LIB")))
(allow file-read* (literal "/dev/urandom") (literal "/dev/random"))
"""


def checked(path):
    require(path.is_absolute() and path.resolve(strict=True) == path and regular(path) > 0,
            "Нужен непустой обычный файл без ссылок.")
    return path


def digest(path):
    with checked(path).open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def revision():
    require(sys.platform == "darwin" and sys.flags.isolated and sys.dont_write_bytecode
            and START <= time.time() < END - 5, "Нужны macOS, -I -B и разрешённое окно.")
    info = T.lstat()
    require(stat.S_ISDIR(info.st_mode) and info.st_uid == os.getuid()
            and not info.st_mode & 0o077 and TOOLS == ROOT / "tools",
            "Нужен закрытый каталог и согласованный снимок.")
    value = checked(T / "revision").read_text(encoding="ascii").strip()
    require(re.fullmatch("[a-f0-9]{40}", value), "Нужен полный SHA.")
    return value


def fresh(path):
    path.mkdir(mode=0o700)
    return path


def isolated(work, limit, project=False, process_limit=300):
    """Проверяем именно политику этой папки. Время проб входит в лимит."""
    require(work.resolve(strict=True) == work and work.is_relative_to(T), "Ссылка в пути запуска.")
    deadline = min(time.time() + limit, END - 3)
    require(deadline - time.time() > 5, "Нет времени на проверку.")
    started = time.monotonic()
    remaining = deadline - time.time()
    cwd = fresh(work / "run")
    tmp = fresh(work / "tmp")
    data = fresh(work / "data")
    config = fresh(work / "config")
    cache = fresh(work / "cache")
    lib = (cwd / "client" if project else cwd) / "native/bin" / preview.LIBRARY
    env = {"HOME": str(work), "CFFIXED_USER_HOME": str(work), "XDG_DATA_HOME": str(data),
           "XDG_CONFIG_HOME": str(config), "XDG_CACHE_HOME": str(cache),
           **{k: str(tmp) for k in ("TMPDIR", "TMP", "TEMP")}}

    def invoke(exe, args, timeout):
        budget = min(timeout, remaining - (time.monotonic() - started), END - time.time() - 3)
        require(budget > 0 and time.time() >= START, "Истёк лимит проверки.")
        command = ["/usr/bin/sandbox-exec", "-D", f"ROOT={work}", "-D", f"LIB={lib}",
                   "-D", f"APP={ENGINE.parents[2]}", "-D", f"EXE={exe}",
                   "-p", POLICY, str(exe), *args]
        with subprocess.Popen(command, cwd=cwd, stdin=subprocess.DEVNULL,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                              env={**env, "LC_ALL": "C" if exe != ENGINE else "en_US.UTF-8"},
                              close_fds=True, start_new_session=True) as proc:
            try:
                out, err = proc.communicate(timeout=budget)
            finally:
                try:
                    os.killpg(proc.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                proc.wait(timeout=2)
            return proc.returncode, out, err

    def probe(command, path):
        return invoke("/bin/sh", ["-c", command, "probe", str(path)], 3)

    local = work / "probe"
    require(probe('printf "ok\\n" > "$1" && IFS= read -r s < "$1" && printf %s "$s"', local)
            == (0, b"ok", b"") and checked(local).read_bytes() == b"ok\n",
            "Нет подтверждения записи внутри границы.")
    for name in ("outside-a", "outside-b"):
        outside = fresh(work.parent / name)
        marker = outside / "marker"
        marker.write_bytes(b"no\n")
        target = outside / "new"
        for script, path in [('IFS= read -r s < "$1"', marker), ('printf FAIL > "$1"', target)]:
            code, out, err = probe(script, path)
            require(code > 0 and not out and os.fsencode(path) in err
                    and b"Operation not permitted" in err, "Не подтверждён отказ ОС.")
        require(checked(marker).read_bytes() == b"no\n" and not os.path.lexists(target),
                "Изменён внешний контрольный каталог.")

    def godot(args, **options):
        # Совместим с check_preview.run. Не наследуем переданные окружение и cwd.
        require(args[0] == ENGINE and "--headless" in args, "Недопустимый запуск.")
        code, out, err = invoke(ENGINE, ["--audio-driver", "Dummy", "--disable-crash-handler",
                                       *args[1:]], min(process_limit, options.get("timeout", limit)))
        require(code == 0 and not err and b"ERROR:" not in out and b"panicked at" not in out
                and b"WARNING: ObjectDB instances leaked" not in out,
                "Ошибка изолированного запуска.")
        return subprocess.CompletedProcess(args, code, out.decode("utf-8"), "")
    return godot


def app_hashes(app):
    return {path: digest(app / path) for path in (EXE, PACK, LIB)}


def verified(sha):
    manifest = json.loads(checked(T / "verified.json").read_bytes())
    require(manifest["revision"] == sha and manifest["components"] == app_hashes(APP),
            "Распаковка не совпадает с проверенным архивом.")


def copy_tree(source, dest):
    require(source.resolve(strict=True) == source and source.is_dir(), "Нет дерева клиента.")
    for path in source.rglob("*"):
        mode = path.lstat().st_mode
        require(stat.S_ISDIR(mode) or stat.S_ISREG(mode) and path.stat().st_nlink == 1,
                "Недопустимый объект в дереве клиента.")
    shutil.copytree(source, dest, copy_function=shutil.copyfile)


def previous(work):
    archive = checked(T / "preview4.zip")
    require(digest(archive) == PREVIOUS, "Неверная контрольная сумма Preview-4.")
    with zipfile.ZipFile(archive) as source:
        for path, dest in [(PACK, work / "previous.pck"), (LIB, work / "previous.dylib")]:
            names = [name for name in source.namelist() if name.endswith(NAME + ".app/" + path)]
            require(len(names) == 1, "Не найден единственный компонент Preview-4.")
            with source.open(names[0]) as src, dest.open("xb") as dst:
                shutil.copyfileobj(src, dst)


def scene(case, sha):
    verified(sha)
    upgrade = case == "upgrade"
    if upgrade:
        case = "return_blade"
    parent = Path(tempfile.mkdtemp(prefix=case + "-", dir=T))
    work = fresh(parent / "sandbox")
    cwd = work / "run"
    if case in ENTRY_CHECKS:
        limit = ENTRY_CHECKS[case][0]
    elif case in UI:
        limit = 30 if case == "bag_entry" else 15
    else:
        limit = 120
    project = case in UI and case != "bag_entry"
    runner = isolated(work, limit, project, 20 if case in {"tempo_entry", "pause_entry"} else limit)
    if project:
        source = T / "mac/sandbox/run/client"
        copy_tree(source, cwd / "client")
    else:
        native = cwd / "native/bin"
        native.mkdir(parents=True)
        lib = native / preview.LIBRARY
        script = work / ("bag_entry.gd" if case == "bag_entry" else "verify.gd")
        scripts = TOOLS if case == "pause_entry" else ROOT / "client/verification"
        shutil.copyfile(checked(scripts / (case + ".gd")), script)
        root = fresh(work / ("gl-studio-bag" if case == "bag_entry" else "gl-studio-" + case))
        (root / ".gl-test").touch(exist_ok=False)
        pack = work / "current.pck"
        shutil.copyfile(APP / PACK, pack)
        require(digest(pack) == digest(APP / PACK), "Изменён PCK.")
        if case == "return_blade":
            shutil.copyfile(checked(preview.FIXTURE), root / "old.glsave")
        if upgrade:
            previous(work)
        else:
            shutil.copyfile(APP / LIB, lib)
            require(digest(lib) == digest(APP / LIB), "Изменена библиотека.")
    if case in UI:
        log = work / ("ui.log" if project else "entry.log")
        args = [ENGINE, "--headless", "--fixed-fps", "60", "--log-file", log]
        if project:
            args += ["--path", "client", "--script", f"res://verification/{case}.gd"]
        else:
            args += ["--main-pack", pack, "--script", script, "--", root]
        output = runner(args).stdout
        expected = "GL_BAG_ENTRY_OK" if case == "bag_entry" else f"GL_UI_{case.upper()}_OK"
        journal = checked(log).read_text(encoding="utf-8")
        markers = lambda text: [line for line in text.splitlines() if "GL_" in line]
        require(markers(output) == [expected] and markers(journal) in ([], [expected])
                and "ERROR:" not in journal, "Не подтверждена проверка интерфейса.")
        print(expected)
        return
    if case in ENTRY_CHECKS:
        preview.MARKERS[case] = ENTRY_CHECKS[case][1]
        print(preview.run(ENGINE, pack, cwd, root, case, "check", runner=runner))
        return
    if case in ("assets", "field_peak"):
        part = "check" if case == "assets" else "peak"
        print(preview.run(ENGINE, pack, cwd, root, "assets", part, runner=runner))
        return
    if case == "pause_entry":
        preview.MARKERS[case] = "GL_PAUSE_ENTRY"
    if upgrade:
        shutil.copyfile(work / "previous.dylib", lib)
    first = work / "previous.pck" if upgrade else pack
    print(preview.run(ENGINE, first, cwd, root, case, "play", upgrade, runner=runner))
    require(not work.is_symlink() and not any(p.is_symlink() for p in work.rglob("*")),
            "Появилась ссылка перед повторным входом.")
    if upgrade:
        before = preview.campaign_files(root)
        checked(lib).unlink()
        shutil.copyfile(APP / LIB, lib)
    require(digest(lib) == digest(APP / LIB) and digest(pack) == digest(APP / PACK),
            "Компоненты изменились перед повторным входом.")
    marker = preview.run(ENGINE, pack, cwd, root, case, "reopen", upgrade, runner=runner)
    if upgrade:
        require(before == preview.campaign_files(root), "Чтение изменило прежнюю кампанию.")
        print("GL_STUDIO_UPGRADE_OK")
    print(marker)


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    os.umask(0o077)
    require(len(sys.argv) == 2 and sys.argv[1] in SCENES | {"native", "export", "seal"},
            "Нужно имя одного этапа.")
    sha = revision()
    case = sys.argv[1]
    if case in SCENES:
        scene(case, sha)
    else:
        import studio_package
        studio_package.run(case, sha, isolated, app_hashes)
