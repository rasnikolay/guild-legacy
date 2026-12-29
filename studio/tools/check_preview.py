"""Проверка доверенной локальной сборки macOS arm64. PCK и dylib исполняют код."""
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile


PROJECT = Path(__file__).resolve().parents[1]
LIBRARY = "libguild_studio.dylib"
FIXTURE = PROJECT / "adapter/tests/fixtures/equipped-v3.json"
MARKERS = {
    "story": "GL_STUDIO",
    "tempo_entry": "GL_TEMPO_ENTRY",
    "atlas": "GL_ATLAS",
    "copies": "GL_COPIES",
    "return_blade": "GL_RETURN_BLADE",
    "level": "GL_LEVEL",
    "salvage": "GL_SALVAGE",
    "carry": "GL_CARRY",
    "rescue": "GL_RESCUE",
    "assets": "GL_RESOURCES",
    "chooser": "GL_CHOOSER",
}


def inputs(app, scenario):
    if app.anchor != "/" or ".." in app.parts or app.name != "Guild Legacy Studio.app":
        raise SystemExit("Нужен абсолютный путь к Guild Legacy Studio.app")
    # Стандартные пути macOS /tmp и /var ведут в /private.
    if app.parts[1] in ("tmp", "var"):
        alias = Path("/") / app.parts[1]
        if alias.resolve(strict=True) == Path("/private") / alias.name:
            app = Path("/private") / app.relative_to("/")

    pack = app / "Contents/Resources/Guild Legacy Studio.pck"
    library = app / "Contents/Frameworks" / LIBRARY
    script = PROJECT / "client/verification" / f"{scenario}.gd"
    fixture = FIXTURE if scenario in ("copies", "return_blade") else None
    if scenario == "level":
        fixture = FIXTURE.with_name("before-level-v3.json")
    if scenario == "carry":
        fixture = FIXTURE.with_name("v2.json")
    for path in (pack, library, script, fixture):
        if path is not None and (path.resolve(strict=True) != path
                                 or not path.is_file() or not path.stat().st_size):
            raise SystemExit("Нужны непустые файлы без символических ссылок")

    executable = shutil.which(os.environ.get("GODOT", "godot"))
    if not executable:
        raise SystemExit("Не найден отдельный исполняемый файл godot")
    godot = Path(executable).resolve(strict=True)
    if godot.name.lower() != "godot" or any(app.samefile(parent) for parent in godot.parents):
        raise SystemExit("Нужен отдельный godot вне проверяемого приложения")
    return godot, pack, library, script, fixture


def run(godot, pack, cwd, root, scenario, part, upgrade=False, *, runner=None):
    env = os.environ.copy()
    # Рабочие файлы Godot не должны попадать в пустую папку сценария восстановления.
    workspace = root.parent
    for key in ("HOME", "CFFIXED_USER_HOME", "XDG_DATA_HOME", "XDG_CONFIG_HOME",
                "XDG_CACHE_HOME", "TMPDIR", "TMP", "TEMP"):
        env[key] = str(workspace)
    log = workspace / f"test-{part}.log"
    args = [godot, "--main-pack", pack, "--headless", "--fixed-fps", "60",
            "--quit-after", "18000", "--log-file", log, "--script", workspace / "verify.gd",
            "--", root, part]
    if upgrade:
        args.append("upgrade")
    try:
        result = (runner or subprocess.run)(args, cwd=cwd, env=env, capture_output=True, timeout=120,
                                text=True, encoding="utf-8", errors="replace")
    except subprocess.TimeoutExpired:
        raise SystemExit(f"{scenario} {part} превысил лимит 120 с") from None

    if log.is_symlink() or not log.is_file():
        raise SystemExit(f"{scenario} {part} не создал обычный файл журнала")
    journal = log.read_text(encoding="utf-8", errors="replace")
    diagnostics = "\n".join((result.stdout, result.stderr, journal))
    if result.returncode or "ERROR:" in diagnostics:
        raise SystemExit(f"{scenario} {part} завершился с ошибкой Godot (код {result.returncode})")

    # Godot может продублировать строку stdout в журнале.
    expected = f"{MARKERS[scenario]}_{part.upper()}_OK"
    markers = [line for line in result.stdout.splitlines() if "GL_" in line]
    logged = [line for line in journal.splitlines() if "GL_" in line]
    if markers != [expected] or "GL_" in result.stderr or logged not in ([], [expected]):
        raise SystemExit(f"{scenario} {part} не дал однозначного результата")
    return expected


def campaign_files(root):
    folder = root / "r02-studio-v4"
    if root.is_symlink() or any(path.is_symlink() for path in root.rglob("*")):
        raise SystemExit("Временная папка содержит ссылку")
    files = {path.relative_to(folder): path.read_bytes()
             for path in folder.rglob("*") if path.is_file()}
    if not any(path.name == "studio-current.bin" for path in files):
        raise SystemExit("Нет снимка для сверки")
    return files


def check(app, scenario, previous=None):
    if sys.platform != "darwin" or platform.machine() != "arm64":
        raise SystemExit("Для проверки нужна macOS arm64")
    try:
        godot, pack, library, script, fixture = inputs(app, scenario)
        if previous is not None:
            if scenario != "return_blade":
                raise SystemExit("Смена версии поддерживается в сценарии return_blade")
            _, first_pack, first_library, _, _ = inputs(previous, scenario)
        else:
            first_pack, first_library = pack, library
        prefix = "gl-chooser-" if scenario == "chooser" else "gl-inspect-"
        with tempfile.TemporaryDirectory(prefix=prefix) as directory:
            workspace = Path(directory).resolve(strict=True)
            root = workspace / f"gl-studio-{scenario}"
            root.mkdir()
            sentinel = root / ".gl-test"
            sentinel.touch(exist_ok=False)
            cwd = workspace / "run"
            native = cwd / "native/bin"
            native.mkdir(parents=True)
            shutil.copy2(first_library, native / LIBRARY)
            shutil.copyfile(script, workspace / "verify.gd")
            if fixture is not None:
                shutil.copyfile(fixture, root / "old.glsave")

            if scenario == "chooser":
                (workspace / ".gl-test").touch(exist_ok=False)
                (workspace / "Documents/Перенос").mkdir(parents=True)
                (workspace / "Documents/Проверка.glstudio").touch(exist_ok=False)
            if scenario in ("assets", "chooser"):
                print(run(godot, pack, cwd, root, scenario, "check"))
                return

            play = run(godot, first_pack, cwd, root, scenario, "play", previous is not None)
            if (workspace.is_symlink() or not sentinel.is_file()
                    or any(path.is_symlink() for path in workspace.rglob("*"))):
                raise SystemExit("Временная папка не прошла проверку перед повторным запуском")
            if previous is not None:
                before = campaign_files(root)
                shutil.copy2(library, native / LIBRARY)
            reopen = run(godot, pack, cwd, root, scenario, "reopen", previous is not None)
            if previous is not None and before != campaign_files(root):
                raise SystemExit("Чтение новой версией изменило файлы кампании")
    except (OSError, RuntimeError):
        raise SystemExit("Проверьте файлы сборки, сценарий, временную папку и godot") from None
    print(play)
    print(reopen)
    if previous is not None:
        print("GL_STUDIO_UPGRADE_OK")


if __name__ == "__main__":
    if len(sys.argv) not in (3, 5) or sys.argv[2] not in MARKERS or (
            len(sys.argv) == 5 and sys.argv[3] != "--from"):
        raise SystemExit('python3 -B tools/check_preview.py "/absolute/path/Guild Legacy Studio.app" '
                         + '|'.join(MARKERS) + ' [--from "/older/Guild Legacy Studio.app"]')
    check(Path(sys.argv[1]), sys.argv[2], Path(sys.argv[4]) if len(sys.argv) == 5 else None)
