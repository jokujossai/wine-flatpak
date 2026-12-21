"""Plan, render and verify the numbered Flatpak SDK builds."""

import argparse
import configparser
import json
import re
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASE_ID = "io.github.jokujossai.wine.base"
SOURCE_DIRS = ("arm64", "base", "extension", "game", "wine")


def source_files():
    paths = subprocess.check_output(
        ["git", "-c", f"safe.directory={ROOT}", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", *SOURCE_DIRS],
        cwd=ROOT,
    ).decode().split("\0")
    return sorted(Path(name) for name in paths if name and (ROOT / name).is_file())


def is_manifest(path):
    return len(path.parts) == 3 and path.match("io.github.*/io.github.*.yml")


def build_plan():
    config = json.loads((ROOT / "flatpak-build.json").read_text())
    first, last = config["minSdk"], config["maxSdk"]
    if not all(re.fullmatch(r"[0-9]{2}\.08", value) for value in (first, last)) or first > last:
        raise ValueError("Expected an inclusive minSdk..maxSdk range of YY.08 branches")
    branches = [f"{year:02d}.08" for year in range(int(first[:2]), int(last[:2]) + 1)]
    components = [
        {"id": path.stem, "manifest": path.as_posix()}
        for path in source_files()
        if path.parts[0] in ("extension", "game", "wine") and is_manifest(path)
    ]
    return {"branches": branches, "latest": last, "components": components}


def render(branch):
    # Copy manifest inputs together so relative module, patch and script paths still work.
    output = ROOT / ".sdk-manifests" / branch
    for path in source_files():
        source = ROOT / path
        target = output / path
        target.parent.mkdir(parents=True, exist_ok=True)
        if is_manifest(path):
            target.write_text(source.read_text().replace("SDK_BRANCH", branch))
        else:
            shutil.copy2(source, target)
    print(output)


def verify(repo, plan):
    refs = subprocess.check_output(["ostree", f"--repo={repo}", "refs"], text=True).splitlines()
    published = {ref for ref in refs if ref.startswith(("app/", "runtime/"))}
    unexpected = [ref for ref in published if ref.rsplit("/", 1)[-1] not in plan["branches"]]
    expected = set()
    for branch in plan["branches"]:
        expected.add(f"app/{BASE_ID}/x86_64/{branch}")
        for component in plan["components"]:
            kind = "app" if component["manifest"].startswith("game/") else "runtime"
            expected.add(f"{kind}/{component['id']}/x86_64/{branch}")
    missing = sorted(expected - published)
    if missing or unexpected:
        raise SystemExit(f"Missing refs: {missing}\nUnexpected branches: {sorted(unexpected)}")
    for branch in plan["branches"]:
        for component in plan["components"]:
            if not component["manifest"].startswith("game/"):
                continue
            ref = f"app/{component['id']}/x86_64/{branch}"
            metadata = configparser.ConfigParser(interpolation=None)
            metadata.read_string(subprocess.check_output(
                ["ostree", f"--repo={repo}", "cat", ref, "/metadata"], text=True
            ))
            if metadata["Application"]["runtime"] != f"org.freedesktop.Platform/x86_64/{branch}":
                raise SystemExit(f"{ref} targets the wrong Freedesktop runtime")
            for section in metadata.sections():
                if section.startswith("Extension io.github.jokujossai."):
                    # Flatpak's own .Locale, .Debug and .Sources may omit a version.
                    versions = metadata[section].get("versions", metadata[section].get("version", branch))
                    if set(versions.strip(";").split(";")) != {branch}:
                        raise SystemExit(f"{ref}: {section} requests {versions}")
    print(f"Verified {len(expected)} component refs across {', '.join(plan['branches'])}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("plan")
    commands.add_parser("render").add_argument("branch", nargs="?", help="defaults to maxSdk")
    commands.add_parser("verify").add_argument("repo")
    args = parser.parse_args()
    plan = build_plan()
    if args.command == "plan":
        print(json.dumps(plan))
    elif args.command == "render":
        branch = args.branch or plan["latest"]
        if branch not in plan["branches"]:
            parser.error(f"Choose a supported branch: {', '.join(plan['branches'])}")
        render(branch)
    else:
        verify(args.repo, plan)


if __name__ == "__main__":
    main()
