"""Compare a prepared GuildBattle with the Rust first_exchange example."""
import json
import re
import subprocess

from engine import GAME, GODOT, ROOT

SPEEDS = ("1", "2", "4")
PREFIX = "GL_EXCHANGE "


def run(label, args, timeout):
    # Keep local paths and raw engine diagnostics out of the report.
    try:
        result = subprocess.run(args, cwd=ROOT, capture_output=True, timeout=timeout,
                                text=True, encoding="utf-8", errors="replace")
    except subprocess.TimeoutExpired:
        raise SystemExit(f"{label}: timed out") from None
    except OSError:
        raise SystemExit(f"{label}: could not start") from None
    if result.returncode:
        raise SystemExit(f"{label}: exit code {result.returncode}")
    if "ERROR:" in result.stdout or "ERROR:" in result.stderr:
        raise SystemExit(f"{label}: reported an error")
    return result.stdout.splitlines()


def rust_event(line):
    """Translate the example's Debug output, without simulating combat."""
    tick, _, body = line.partition(" ")
    if not tick.isdecimal():
        raise SystemExit("Missing Rust event tick")
    event = {"tick": int(tick)}
    if match := re.fullmatch(r"Selected\((\d+)\)", body):
        event.update(kind="selected", target_id=int(match[1]))
    elif match := re.fullmatch(r"Started\((Basic|Counter)\((\d+)\)\)", body):
        event.update(kind="started", attack=match[1].lower(), target_id=int(match[2]))
    elif match := re.fullmatch(
            r"Contact \{ attack: (Basic|Counter)\((\d+)\), damage: (\d+), hp: (\d+) \}", body):
        attack, enemy, damage, hp = match.groups()
        event.update(kind="contact", attack=attack.lower(), target_id=int(enemy),
                     damage=int(damage), hp=int(hp),
                     recipient="hero" if attack == "Counter" else f"enemy:{enemy}")
    elif match := re.fullmatch(r"Finished\((Victory|Defeat)\)", body):
        event.update(kind="finished", outcome=match[1].lower())
    else:
        raise SystemExit("Unrecognized first_exchange event")
    return event


def check():
    lines = run("Godot", [GODOT, "--headless", "--path", str(GAME), "--script",
                          "res://verification/first_exchange.gd"], timeout=30)
    records = [line.removeprefix(PREFIX) for line in lines if line.startswith(PREFIX)]
    if len(records) != 1:
        raise SystemExit("Expected one GL_EXCHANGE record from Godot")
    try:
        traces = json.loads(records[0])
    except json.JSONDecodeError:
        raise SystemExit("Invalid GL_EXCHANGE record") from None
    if not isinstance(traces, dict) or set(traces) != set(SPEEDS):
        raise SystemExit("Expected Godot traces for 1x, 2x and 4x")

    for speed in SPEEDS:
        lines = run(f"Rust {speed}x", ["cargo", "run", "--quiet", "--locked", "-p",
                                      "guild-core", "--example", "first_exchange",
                                      "--", speed], timeout=600)
        expected = [rust_event(line) for line in lines]
        order = {"tick": 0, "kind": "selected", "target_id": 2}
        if expected[:1] != [order] or expected.count(order) != 1:
            raise SystemExit(f"Rust {speed}x: expected the queued order once on the first tick")
        if not any(event.get("recipient") == "hero" for event in expected):
            raise SystemExit(f"Rust {speed}x: missing counter contact")
        kinds = [event["kind"] for event in expected]
        if kinds.count("finished") != 1 or kinds[-1] != "finished":
            raise SystemExit(f"Rust {speed}x: expected one final outcome")
        actual = traces[speed]
        if not isinstance(actual, list) or len(actual) != len(expected):
            raise SystemExit(f"Godot {speed}x: unexpected event count")
        for index, (received, reference) in enumerate(zip(actual, expected)):
            if received != reference:
                raise SystemExit(f"Godot {speed}x: event {index} differs at tick {reference['tick']}")
    print("GuildBattle: pause, contacts and outcome match Rust at 1x, 2x and 4x.")


if __name__ == "__main__":
    check()
