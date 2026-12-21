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

# Use only the emulator DLL from the pinned upstream binary release.
download https://github.com/AndreRH/hangover/releases/download/hangover-10.18/hangover_10.18_dlls.tar \
    0b9685bf823435b4e7f8fdac1b0c867e52304f00a121998840e41dceb60e8f64 fex.tar
tar -xf fex.tar -C "$WINEPREFIX/drive_c/windows/system32" libarm64ecfex.dll
timeout 90s wine reg add 'HKLM\Software\Microsoft\Wow64\amd64' /ve /t REG_SZ /d libarm64ecfex.dll /f
run_probe x86_64 'x86_64 probe passed'
run_probe aarch64 'ARM64 probe passed'
timeout 90s wineserver -w
