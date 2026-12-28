"""Одноразовый вход из проверенной распаковки. Только по команде владельца выпуска."""

from datetime import datetime, timezone
import os
from pathlib import Path
import signal
import stat
import subprocess
import sys
import time

T = Path("/private/tmp/gl-20261228-080050")
ENTRY = T / "entry"
NAME = "Guild Legacy Studio"
APP = T / "unpacked" / (NAME + ".app")
BINARY = APP / "Contents/MacOS" / NAME
START = datetime(2026, 12, 28, 5, 0, 50, tzinfo=timezone.utc).timestamp()
END = datetime(2026, 12, 28, 5, 26, tzinfo=timezone.utc).timestamp()

# Один и тот же профиль для положительного и отрицательных контролей и входа.
# В частности, нет fork, сети, mach-lookup, устройств и доступа к другим домам.
PROFILE = """
(version 1)
(deny default)
(allow process-exec (literal (param "EXE")))
(allow file-read* file-map-executable
    (subpath "/System/Library") (subpath "/usr/lib")
    (subpath (param "APP")) (literal (param "EXE")))
(allow file-read* file-write* (subpath (param "ROOT")))
"""


def require(ok, reason):
    if not ok:
        raise SystemExit(reason)


def check_window():
    now = time.time()
    require(START <= now < END - 25, "Вне разрешённого окна или нет запаса на остановку.")


def regular(path):
    info = path.lstat()
    require(stat.S_ISREG(info.st_mode) and info.st_nlink == 1, "Ожидался отдельный файл.")
    return info.st_size


def prepare():
    # До первого обращения к файловой системе отсекаем произвольные пути.
    require(sys.platform == "darwin" and sys.argv[1:] == [str(APP), str(ENTRY)],
            "Нужны точные APP из unpacked и новый T/entry по плану выпуска.")
    check_window()
    for path in (T, APP.parent, APP, APP / "Contents", BINARY.parent,
                 APP / "Contents/Resources", APP / "Contents/Frameworks"):
        info = path.lstat()
        require(stat.S_ISDIR(info.st_mode) and info.st_uid == os.getuid()
                and not info.st_mode & (0o077 if path == T else 0o022),
                "Недопустимый каталог распаковки или владелец.")
    for path in (BINARY, APP / "Contents/Resources" / (NAME + ".pck"),
                 APP / "Contents/Frameworks/libguild_studio.dylib"):
        require(regular(path) > 0, "Пустой компонент приложения.")
    ENTRY.mkdir(mode=0o700)
    for name in ("cwd", "home", "tmp", "data", "config", "cache"):
        (ENTRY / name).mkdir(mode=0o700)


def run(exe, args, timeout):
    check_window()
    env = {"LC_ALL": "en_US.UTF-8" if exe == BINARY else "C", "HOME": str(ENTRY / "home"),
           "CFFIXED_USER_HOME": str(ENTRY / "home"),
           "XDG_DATA_HOME": str(ENTRY / "data"), "XDG_CONFIG_HOME": str(ENTRY / "config"),
           "XDG_CACHE_HOME": str(ENTRY / "cache"),
           **{k: str(ENTRY / "tmp") for k in ("TMPDIR", "TMP", "TEMP")}}
    cmd = ["/usr/bin/sandbox-exec", "-D", f"ROOT={ENTRY}", "-D", f"APP={APP}",
           "-D", f"EXE={exe}", "-p", PROFILE, str(exe), *args]
    with subprocess.Popen(cmd, cwd=ENTRY / "cwd", env=env, close_fds=True,
                          start_new_session=True, stdin=subprocess.DEVNULL,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE) as proc:
        try:
            out, err = proc.communicate(timeout=timeout)
        finally:
            # Включая прерывание родителя и остаток группы после выхода лидера.
            try:
                os.killpg(proc.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            proc.wait(timeout=2)
        return proc.returncode, out, err


def probe(script, path):
    return run("/bin/sh", ["-c", script, "probe", str(path)], 3)


def controls():
    inside = ENTRY / "probe"
    result = probe(r'printf "ok\n" > "$1" && IFS= read -r v < "$1" && '
                   r'[ "$v" = ok ] && printf PASS', inside)
    require(result == (0, b"PASS", b"") and regular(inside) == 3
            and inside.read_bytes() == b"ok\n", "Не подтверждён доступ внутри границы.")
    for name in ("deny-a", "deny-b"):
        outside = T / name
        outside.mkdir(mode=0o700)
        marker = outside / "marker"
        target = outside / "new"
        value = (name + "\n").encode()
        marker.write_bytes(value)
        require(marker.read_bytes() == value, "Недоступна контрольная метка.")
        for script, path in [('IFS= read -r v < "$1"', marker), ('printf FAIL > "$1"', target)]:
            code, out, err = probe(script, path)
            require(code > 0 and not out and os.fsencode(path) in err
                    and b"Operation not permitted" in err,
                    "Не подтверждён отказ ОС на контрольном пути.")
        require(marker.read_bytes() == value and not os.path.lexists(target),
                "Изменено внешнее контрольное дерево.")


def traces(folder):
    require(stat.S_ISDIR(folder.lstat().st_mode), "Подмена тестового дома.")
    for path in folder.iterdir():
        mode = path.lstat().st_mode
        require(not stat.S_ISLNK(mode), "Ссылка в тестовом доме.")
        if stat.S_ISDIR(mode):
            if path.name == "r02-studio-v4":
                yield path
            else:
                yield from traces(path)


def entry():
    log = ENTRY / "entry.log"
    require(not os.path.lexists(log) and all(
        stat.S_ISDIR((ENTRY / name).lstat().st_mode) and not any((ENTRY / name).iterdir())
        for name in ("cwd", "home", "data")
    ), "Рабочие каталоги не пусты или есть прежний журнал.")
    code, out, err = run(BINARY, ["--headless", "--audio-driver", "Dummy",
                                  "--disable-crash-handler", "--fixed-fps", "60",
                                  "--quit-after", "180", "--log-file", str(log)], 20)
    require(code == 0 and not err, "Ошибка запуска или сообщения stderr.")
    require(regular(log) > 0, "Нет журнала входа.")
    output = out + b"\n" + log.read_bytes()
    require(b"Godot Engine" in output and not any(token in output for token in
            (b"ERROR:", b"WARNING: ObjectDB instances leaked", b"panicked at")),
            "Нет подтверждения запуска или в журнале ошибка.")
    # Только новый тестовый дом. Движок сам создаёт user://, а GuildStudio
    # при первом init создаёт демонстрационную запись. Её содержимое не читаем.
    roots = [root for base in ("home", "data") for root in traces(ENTRY / base)]
    require(len(roots) == 1 and regular(roots[0] / "studio-current.bin") > 0,
            "Не подтверждена инициализация из распаковки.")
    print("GL_STUDIO_BINARY_OK")


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    try:
        prepare()
        controls()
        entry()
    except (OSError, subprocess.SubprocessError, KeyboardInterrupt) as exc:
        raise SystemExit(f"Проверка входа остановлена ({type(exc).__name__}).") from None
