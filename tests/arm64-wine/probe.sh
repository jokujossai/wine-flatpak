#!/usr/bin/env bash
set -euo pipefail

repo=$(git rev-parse --show-toplevel)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
test "$(uname -m)" = aarch64
echo "Host page size: $(getconf PAGESIZE)"

download() {
    local url=$1 checksum=$2 file=$3
    curl --fail --location --retry 3 "$url" --output "$file"
    echo "$checksum  $file" | sha256sum --check
}

# Use the same Wine source and checksum as the shipped WoW64 build.
manifest="$repo/wine/io.github.jokujossai.wine.Version.wine-10-wow64/io.github.jokujossai.wine.Version.wine-10-wow64.yml"
read -r wine_url wine_sha < <(/usr/bin/python3 - "$manifest" <<'PY'
import sys
import yaml

with open(sys.argv[1]) as manifest:
    modules = yaml.safe_load(manifest)["modules"]
wine = next(m for m in modules if isinstance(m, dict) and m["name"] == "wine")
archive = next(s for s in wine["sources"] if s["type"] == "archive")
print(archive["url"], archive["sha256"])
PY
)
download "$wine_url" "$wine_sha" wine.tar.xz
mkdir source toolchain build
tar -xf wine.tar.xz --strip-components=1 -C source

download https://github.com/mstorsjo/llvm-mingw/releases/download/20251021/llvm-mingw-20251021-ucrt-ubuntu-22.04-aarch64.tar.xz \
    50fa37549333a68558eea03dcd919df48a6a8b19798147b863e3b921dfd69a85 toolchain.tar.xz
tar -xf toolchain.tar.xz --strip-components=1 -C toolchain
export PATH="$work/toolchain/bin:$PATH"

cd build
../source/configure --prefix="$work/install" --disable-tests --with-mingw=clang --enable-archs=arm64ec,aarch64
make -j"$(nproc)" -s
make -s install
cd "$work"
export PATH="$work/install/bin:$PATH"
export WINEPREFIX="$work/prefix"

for arch in aarch64 x86_64; do
    "$arch-w64-mingw32-clang" "$repo/tests/arm64-wine/hello.c" -o "$arch.exe"
done

run_probe() {
    local arch=$1 expected=$2
    timeout 90s wine "$work/$arch.exe" | tr -d '\r' | grep -Fx "$expected"
}

timeout 120s wineboot --init
run_probe aarch64 'ARM64 probe passed'

# Exercise the exact DLL packaged by the Flatpak extension.
fex_id=io.github.jokujossai.wine.Emulation.FEX
read -r fex_url fex_sha < <(/usr/bin/python3 - "$repo/arm64/$fex_id/$fex_id.yml" <<'PY'
import sys
import yaml

with open(sys.argv[1]) as manifest:
    source, = yaml.safe_load(manifest)["modules"][0]["sources"]
print(source["url"], source["sha256"])
PY
)
download "$fex_url" "$fex_sha" fex.tar
tar -xf fex.tar -C "$WINEPREFIX/drive_c/windows/system32" libarm64ecfex.dll
timeout 90s wine reg add 'HKLM\Software\Microsoft\Wow64\amd64' /ve /t REG_SZ /d libarm64ecfex.dll /f
run_probe x86_64 'x86_64 probe passed'
run_probe aarch64 'ARM64 probe passed'
timeout 90s wineserver -w

if [[ -n ${FLATPAK_PROBE_INPUT:-} ]]; then
    mkdir -p "$FLATPAK_PROBE_INPUT/files/wine" "$FLATPAK_PROBE_INPUT/files/tests"
    mv install "$FLATPAK_PROBE_INPUT/files/wine/wine-10-arm64"
    cp aarch64.exe x86_64.exe "$FLATPAK_PROBE_INPUT/files/tests/"
fi
