#!/bin/bash
set -euo pipefail

branch=${1:?expected SDK branch}
base="app/io.github.jokujossai.wine.base/aarch64/$branch"
fex="runtime/io.github.jokujossai.wine.Emulation.FEX/aarch64/$branch"
test "$(uname -m)" = aarch64
cd "$(mktemp -d)"

flatpak-builder --disable-rofiles-fuse --repo=repo base-build /fixture/base.json
flatpak remote-add --user --no-gpg-verify probe "file://$PWD/repo"
flatpak install --user -y probe "$base"
flatpak-builder --user --disable-rofiles-fuse --repo=repo fex-build /fixture/fex.yml

# Test a fresh install with both refs already available in the same remote.
flatpak uninstall --user -y "$base"
flatpak remote-info --user probe "$fex" >/dev/null
flatpak install --user -y probe "$base"
run() { timeout 120s flatpak run --user --arch=aarch64 --branch="$branch" "$@" ; }
app=io.github.jokujossai.wine.base
native() { run "$app" /app/tests/aarch64.exe | tr -d '\r' | grep -Fx 'ARM64 probe passed'; }
wait_for_wine() { run --command=/app/wine/wine-10-arm64/bin/wineserver "$app" -w; }

without_fex() {
    if flatpak info --user "$fex" >/dev/null 2>&1; then
        echo 'Unexpected installed FEX ref' >&2
        return 1
    fi
    native
    if run "$app" /app/tests/x86_64.exe >x64.log 2>&1; then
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
run "$app" /app/tests/x86_64.exe | tr -d '\r' | grep -Fx 'x86_64 probe passed'
native
wait_for_wine
flatpak uninstall --user -y "$fex"
without_fex
# shellcheck disable=SC2016
run --command=sh "$app" -ec 'grep -Fx persisted "$WINEPREFIX/probe-marker"'
