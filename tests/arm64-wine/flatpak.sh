#!/bin/bash
set -euo pipefail

branch=${1:?expected SDK branch}
base="app/io.github.jokujossai.wine.base/aarch64/$branch"
fex="runtime/io.github.jokujossai.wine.Emulation.FEX/aarch64/$branch"
wine_id=io.github.jokujossai.wine.Version.wine-10-arm64
wine="runtime/$wine_id/aarch64/$branch"
base_id=io.github.jokujossai.wine.base
fex_id=io.github.jokujossai.wine.Emulation.FEX
test "$(uname -m)" = aarch64
cd "$(mktemp -d)"

build() {
    if ! flatpak-builder --user --disable-rofiles-fuse --delete-build-dirs --repo=/out/repo "$@"; then
        find .flatpak-builder/build -name config.log -exec grep -B3 -A8 'conftest.*exit\|error:\|error while loading\|not found' {} + | tail -160 >&2
        return 1
    fi
}
build base-build "/manifests/base/$base_id/$base_id.yml"
flatpak remote-add --user --no-gpg-verify probe "file:///out/repo"
flatpak install --user -y probe "$base"
build wine-build "/manifests/arm64/$wine_id/$wine_id.yml"
build fex-build "/manifests/arm64/$fex_id/$fex_id.yml"

# Test a fresh install with both refs already available in the same remote.
flatpak uninstall --user -y "$base"
flatpak remote-info --user probe "$fex" >/dev/null
flatpak install --user -y probe "$base" "$wine"
run() { timeout 120s flatpak run --user --filesystem=/probes:ro --arch=aarch64 --branch="$branch" "$@" ; }
app=io.github.jokujossai.wine.base
native() {
    if ! run "$app" /probes/aarch64.exe | tr -d '\r' | grep -Fx 'ARM64 probe passed'; then
        run --devel --command=gdb "$app" --batch -ex run -ex bt --args \
            /app/wine/wine-10-arm64/bin/wine /probes/aarch64.exe >&2 || true
        return 1
    fi
}
wait_for_wine() { run --command=wineserver "$app" -w; }

without_fex() {
    if flatpak info --user "$fex" >/dev/null 2>&1; then
        echo 'Unexpected installed FEX ref' >&2
        return 1
    fi
    native
    if run "$app" /probes/x86_64.exe >x64.log 2>&1; then
        echo 'x86-64 executable unexpectedly ran without FEX' >&2
        return 1
    fi
    grep -F 'install io.github.jokujossai.wine.Emulation.FEX' x64.log || { cat x64.log; return 1; }
}

without_fex
# Expand WINEPREFIX inside the app sandbox.
# shellcheck disable=SC2016
run --command=sh "$app" -ec 'echo persisted > "$WINEPREFIX/probe-marker"'
# A running wineserver retains its sandbox's extension mounts. Finish the
# current session before starting Wine in the updated Flatpak deployment.
wait_for_wine
flatpak install --user -y probe "$fex"
run --command=test "$app" -r /app/extensions/fex/libarm64ecfex.dll
run "$app" /probes/x86_64.exe | tr -d '\r' | grep -Fx 'x86_64 probe passed'
native
wait_for_wine
flatpak uninstall --user -y "$fex"
without_fex
# shellcheck disable=SC2016
run --command=sh "$app" -ec 'grep -Fx persisted "$WINEPREFIX/probe-marker"'
