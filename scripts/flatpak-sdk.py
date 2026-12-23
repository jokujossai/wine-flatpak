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


def arm64_base(manifest):
    import yaml

    base = yaml.safe_load(manifest)
    # These manifest-wide settings have no Flatpak Builder architecture selector.
    base["sdk-extensions"] = [name for name in base["sdk-extensions"] if name not in {
        "org.freedesktop.Sdk.Compat.i386", "org.freedesktop.Sdk.Extension.toolchain-i386",
        "org.freedesktop.Sdk.Extension.mingw-w64",
    }]
    base["add-extensions"] = {name: point for name, point in base["add-extensions"].items()
                              if ".i386" not in name and not name.startswith("org.freedesktop.Platform.GL32")}
    base["finish-args"] = [arg for arg in base["finish-args"]
                           if not arg.startswith("--env=GST_PLUGIN_SYSTEM_PATH=")]
    base["command"] = "wine"
    return yaml.safe_dump(base, sort_keys=False)


def render(branch, arch):
    # Copy manifest inputs together so relative module, patch and script paths still work.
    output = ROOT / ".sdk-manifests" / branch
    if arch == "aarch64":
        output /= arch
    for path in source_files():
        source = ROOT / path
        target = output / path
        target.parent.mkdir(parents=True, exist_ok=True)
        if is_manifest(path):
            manifest = source.read_text().replace("SDK_BRANCH", branch)
            if arch == "aarch64" and path.stem == BASE_ID:
                manifest = arm64_base(manifest)
            target.write_text(manifest)
        else:
            shutil.copy2(source, target)
    print(output)


def verify(repo, plan, arm64_only):
    refs = subprocess.check_output(["ostree", f"--repo={repo}", "refs"], text=True).splitlines()
    published = {ref for ref in refs if ref.startswith(("app/", "runtime/"))}
    unexpected = [ref for ref in published if ref.rsplit("/", 1)[-1] not in plan["branches"]]
    expected = set()
    arm_extensions = [p.stem for p in source_files() if p.parts[0] == "arm64" and is_manifest(p)]
    for branch in plan["branches"]:
        expected.add(f"app/{BASE_ID}/aarch64/{branch}")
        expected.update(f"runtime/{extension}/aarch64/{branch}" for extension in arm_extensions)
        if arm64_only:
            continue
        expected.add(f"app/{BASE_ID}/x86_64/{branch}")
        for component in plan["components"]:
            kind = "app" if component["manifest"].startswith("game/") else "runtime"
            expected.add(f"{kind}/{component['id']}/x86_64/{branch}")
    missing = sorted(expected - published)
    if missing or unexpected:
        raise SystemExit(f"Missing refs: {missing}\nUnexpected branches: {sorted(unexpected)}")
    if arm64_only and any(ref.split("/")[2] != "aarch64" for ref in published):
        raise SystemExit("Unexpected architecture in ARM64-only repository")
    for ref in sorted(expected):
        kind, _, arch, branch = ref.split("/")
        if kind != "app":
            continue
        metadata = configparser.ConfigParser(interpolation=None)
        metadata.read_string(subprocess.check_output(
            ["ostree", f"--repo={repo}", "cat", ref, "/metadata"], text=True
        ))
        if metadata["Application"]["runtime"] != f"org.freedesktop.Platform/{arch}/{branch}":
            raise SystemExit(f"{ref} targets the wrong Freedesktop runtime")
        for section in metadata.sections():
            if section.startswith("Extension io.github.jokujossai."):
                versions = metadata[section].get("versions", metadata[section].get("version", branch))
                if set(versions.strip(";").split(";")) != {branch}:
                    raise SystemExit(f"{ref}: {section} requests {versions}")
    print(f"Verified {len(expected)} component refs across {', '.join(plan['branches'])}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("plan")
    renderer = commands.add_parser("render")
    renderer.add_argument("branch", nargs="?", help="defaults to maxSdk")
    renderer.add_argument("--arch", choices=("x86_64", "aarch64"), default="x86_64")
    verifier = commands.add_parser("verify")
    verifier.add_argument("repo")
    verifier.add_argument("--arm64-only", action="store_true")
    args = parser.parse_args()
    plan = build_plan()
    if args.command == "plan":
        print(json.dumps(plan))
    elif args.command == "render":
        branch = args.branch or plan["latest"]
        if branch not in plan["branches"]:
            parser.error(f"Choose a supported branch: {', '.join(plan['branches'])}")
        render(branch, args.arch)
    else:
        verify(args.repo, plan, args.arm64_only)


if __name__ == "__main__":
    main()
