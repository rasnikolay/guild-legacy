"""Check local v1/v2 continuation with the prepared GuildProfiles extension."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

from engine import GAME, GODOT, ROOT

FIXTURES = ROOT / "crates/profiles/tests/fixtures"


def run(root, phase):
    env = os.environ.copy()
    for key in ("HOME", "CFFIXED_USER_HOME", "APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME", "XDG_CONFIG_HOME",
                "XDG_CACHE_HOME", "TMPDIR", "TMP", "TEMP", "GL_LEGACY_ROOT"):
        env[key] = root.as_posix()
    args = [GODOT, "--headless", "--path", str(GAME), "--log-file", str(root / f"{phase}.log"),
            "--script", "res://verification/legacy.gd", "--", root.as_posix(), root.name, phase]
    try:
        result = subprocess.run(args, cwd=ROOT, env=env, capture_output=True, timeout=30,
                                text=True, encoding="utf-8", errors="replace")
    except subprocess.TimeoutExpired:
        raise SystemExit(f"Legacy {phase}: timed out") from None
    except OSError:
        raise SystemExit(f"Legacy {phase}: could not start Godot") from None
    lines = result.stdout.splitlines()
    for line in lines:
        if match := re.fullmatch(r"GL_PROFILES_FAIL ([a-z0-9_]+)", line):
            raise SystemExit(f"Legacy {phase}: failed at {match[1]}")
    if result.returncode or "ERROR:" in result.stdout or "ERROR:" in result.stderr:
        raise SystemExit(f"Legacy {phase}: Godot failed (exit {result.returncode})")
    if lines.count(f"GL_LEGACY_OK {phase}") != 1:
        raise SystemExit(f"Legacy {phase}: missing or duplicate result")


def saves(profiles):
    # A committed update also creates previous.glsave and replaces the current file.
    result = {}
    for path in profiles.glob("*/*.glsave"):
        info = path.stat()
        result[path] = (path.read_bytes(), info.st_ino, info.st_mtime_ns)
    return result


def check_copies(originals, saved):
    for path, original in originals.items():
        if saved.get(path) != original:
            raise SystemExit("Legacy: original changed")
    copies = saved.keys() - originals.keys()
    if len(copies) != 2 or any(path.name != "current.glsave" for path in copies):
        raise SystemExit("Legacy: expected exactly two separate copies")
    identities = []
    for path in copies:
        data = json.loads(saved[path][0])
        if data["format"] != 3:
            raise SystemExit("Legacy: expected format 3")
        identities.append(data["body"]["identity"])
    for payload, _, _ in originals.values():
        body = json.loads(payload)["body"]
        if body.get("identity", body) not in identities:
            raise SystemExit("Legacy: copy lost campaign identity or revision")


def check_high_id():
    # Keep the original v2 case as a read-only revision boundary. A separate
    # ordinary revision reaches the reward path with the same full-width ID.
    with tempfile.TemporaryDirectory(prefix="gl-legacy-") as directory:
        root = Path(directory).resolve()
        profiles = root / "profiles"
        source = profiles / f"{2:032x}" / "current.glsave"
        source.parent.mkdir(parents=True)
        document = json.loads((FIXTURES / "v2.json").read_bytes())
        body = document["body"]
        if body["equipped"]["id"] != 2**64 - 1:
            raise SystemExit("Legacy: missing maximum ID in v2 fixture")
        body["identity"]["revision"] = 7
        canonical = json.dumps(body, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
        document["checksum"] = hashlib.sha256(canonical).hexdigest()
        source.write_bytes(json.dumps(document, ensure_ascii=False).encode("utf-8"))
        original = saves(profiles)[source]
        run(root, "reward")
        saved = saves(profiles)
        destinations = [path for path in saved if path != source and path.name == "current.glsave"]
        if len(destinations) != 1 or saved.get(source) != original:
            raise SystemExit("Legacy: reward must be saved in one separate copy")
        current = json.loads(saved[destinations[0]][0])
        new = current["body"]
        prior = [[item["id"], item["damage"]] for item in body["storage"]]
        route = new["expedition"]
        award = route["last"]["reward"]["weapon"]
        if (current["format"] != 3 or new["identity"]["revision"] != 11
                or new["equipped"] != body["equipped"] or new["storage"][:-1] != prior
                or award["id"] != 9 or new["storage"][-1] != [award["id"], award["damage"]]
                or route["active"] is not None or route["gold"] != 5
                or new["experience"] != body["experience"] + 25):
            raise SystemExit("Legacy: high ID changed the original items or the reward")


def check():
    try:
        with tempfile.TemporaryDirectory(prefix="gl-legacy-") as directory:
            root = Path(directory).resolve()
            profiles = root / "profiles"
            for version in (1, 2):
                slot = profiles / f"{version:032x}"
                slot.mkdir(parents=True)
                (slot / "current.glsave").write_bytes((FIXTURES / f"v{version}.json").read_bytes())
            originals = saves(profiles)
            run(root, "copy")
            saved = saves(profiles)
            check_copies(originals, saved)
            run(root, "limit")
            if saves(profiles) != saved:
                raise SystemExit("Legacy: rejected equipment change wrote a save")
        check_high_id()
    except OSError:
        raise SystemExit("Legacy: fixture or temporary directory unavailable") from None
    except (ValueError, KeyError, TypeError):
        raise SystemExit("Legacy: invalid snapshot") from None
    print("GuildProfiles: local v1/v2 copies, revision limit, maximum ID reward and resume OK.")


if __name__ == "__main__":
    if len(sys.argv) != 1:
        raise SystemExit("Legacy: only a fresh temporary directory is allowed")
    check()
