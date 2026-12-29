"""Fast checks of project contracts. No game build, database or external packages."""
import argparse
import json
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]

# Direct, non-test dependencies. Adding one is an explicit boundary review.
ALLOWED = {
    "guild-sdk": {"rand_chacha"},
    "guild-core": {"guild-sdk", "thiserror"},
    "guild-profiles": {"guild-core", "serde", "serde_json", "sha2", "thiserror"},
    "guild-local": {"guild-profiles", "tempfile", "tokio"},
    "guild-postgres": {"guild-profiles", "sqlx"},
    "guild-godot": {"guild-core", "godot", "guild-profiles", "guild-local", "tokio"},
}


def check_deps():
    metadata = json.loads(subprocess.check_output(
        ["cargo", "metadata", "--locked", "--no-deps", "--format-version", "1"], cwd=ROOT))
    packages = {p["name"]: p for p in metadata["packages"]}
    errors = []
    for name in sorted(set(packages) ^ ALLOWED.keys()):
        errors.append(f"{name}: workspace and dependency policy disagree")
    for name, package in packages.items():
        deps = {d["name"] for d in package["dependencies"] if d["kind"] != "dev"}
        for dep in sorted(deps - ALLOWED.get(name, set())):
            errors.append(f"{name} -> {dep}: unreviewed dependency")
    # Studio остаётся за пределами workspace, проверяем оба её манифеста отдельно.
    import sys
    sys.path.insert(0, str(ROOT / "studio/tools"))
    try:
        from native_build import check_dependencies
        check_dependencies(ROOT / "studio")
    except (OSError, KeyError, ValueError) as error:
        errors.append(str(error))
    finally:
        sys.path.pop(0)
    return errors


def check_docs():
    """Check relative inline links and explicit HTML anchors used by project Markdown."""
    pages = [*ROOT.glob("*.md"), *(ROOT / "docs").rglob("*.md"),
             *(ROOT / "crates").glob("*/README.md"), *(ROOT / "game").rglob("README.md")]
    documents = {p: p.read_text(encoding="utf-8") for p in pages}
    errors = []
    for page, text in documents.items():
        for number, line in enumerate(text.splitlines(), 1):
            for link in re.findall(r"\]\(([^)]+)\)", line):
                if link.startswith(("https://", "http://")):
                    continue
                path, _, anchor = link.partition("#")
                target = (page.parent / path).resolve() if path else page
                label = f"{page.relative_to(ROOT)}:{number}"
                if not target.is_relative_to(ROOT) or not target.exists():
                    errors.append(f"{label}: broken link {link}")
                elif anchor and f'<a name="{anchor}"></a>' not in documents.get(target, ""):
                    errors.append(f"{label}: missing explicit anchor {link}")
    return errors


if __name__ == "__main__":
    checks = {"deps": check_deps, "docs": check_docs}
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("area", choices=checks)
    args = parser.parse_args()
    issues = checks[args.area]()
    if issues:
        raise SystemExit("\n".join(issues))
    print(f"{args.area}: OK")
