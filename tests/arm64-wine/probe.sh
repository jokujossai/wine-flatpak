#!/usr/bin/env bash
# Build the Windows test programs with the same cross compiler as the Wine extension.
set -euo pipefail

output=${1:?expected test output directory}
mkdir -p "$output"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
id=io.github.jokujossai.wine.Version.wine-10-arm64
read -r url sha < <(/usr/bin/python3 - "arm64/$id/$id.yml" <<'PY'
import sys
import yaml

with open(sys.argv[1]) as manifest:
    wine = yaml.safe_load(manifest)["modules"][0]
source = next(s for s in wine["sources"] if isinstance(s, dict) and s.get("dest") == "llvm-mingw")
print(source["url"], source["sha256"])
PY
)
curl --fail --location --retry 3 "$url" --output "$work/toolchain.tar.xz"
echo "$sha  $work/toolchain.tar.xz" | sha256sum --check
tar -xf "$work/toolchain.tar.xz" --strip-components=1 -C "$work"
for arch in aarch64 x86_64; do
    "$work/bin/$arch-w64-mingw32-clang" tests/arm64-wine/hello.c -o "$output/$arch.exe"
done
