# Wine Flatpak Games

Custom Flatpak packaging for Windows games using Wine, with gamescope integration for HiDPI scaling.

## Features

- **Modular Architecture**: Custom base runtime with Wine as a separate extension
- **Gamescope Integration**: Built-in upscaling for old games on modern displays
- **Simple Configuration**: Games configured via `config.ini`
- **32-bit Support**: Full multiarch support for old Windows games

## Installation

### Add Repository

```bash
flatpak remote-add --if-not-exists wine-flatpak https://jokujossai.github.io/wine-flatpak/wine-flatpak.flatpakrepo
```

### Install a Game

```bash
flatpak remote-ls --app --columns=application,branch wine-flatpak
read -r -p "SDK branch to install: " sdk
flatpak install wine-flatpak "io.github.jokujossai.wine.minesweeper//$sdk"

# Run the installed branch
flatpak run --branch="$sdk" io.github.jokujossai.wine.minesweeper
```

Existing `stable` installations can switch by installing a numbered branch with the commands above. Both branches use the same application ID and Wine prefix.

### Available Components

| Component | ID | Description |
|-----------|-----|-------------|
| Base Runtime | `io.github.jokujossai.wine.base` | Wine dependencies and utilities |
| Wine 10 | `io.github.jokujossai.wine.Version.wine-10` | Wine 10.x |
| Wine 10 WoW64 | `io.github.jokujossai.wine.Version.wine-10-wow64` | Wine 10.x (unified WoW64 build) |
| Wine 10 ARM64X | `io.github.jokujossai.wine.Version.wine-10-arm64` | Native ARM64 Windows programs on aarch64 |
| FEX | `io.github.jokujossai.wine.Emulation.FEX` | Optional x86-64 Windows program support on aarch64 |
| Wine 9 | `io.github.jokujossai.wine.Version.wine-9` | Wine 9.x (for compatibility) |
| Wine 9 WoW64 | `io.github.jokujossai.wine.Version.wine-9-wow64` | Wine 9.x (unified WoW64 build) |
| Gamescope | `io.github.jokujossai.gamescope` | Upscaling compositor |
| Gecko | `io.github.jokujossai.wine.support.gecko` | IE compatibility |
| Mono 8.1 | `io.github.jokujossai.wine.support.mono81` | .NET for Wine 8.x |
| Mono 9.3 | `io.github.jokujossai.wine.support.mono93` | .NET for Wine 9.x |
| Mono 10.3 | `io.github.jokujossai.wine.support.mono103` | .NET for Wine 10.x |
| Mono 10.4 | `io.github.jokujossai.wine.support.mono104` | .NET for Wine 11.x |
| Minesweeper | `io.github.jokujossai.wine.minesweeper` | Example game |

### Run a Windows executable on ARM64

On an aarch64 host, install the base and Wine extension on the same numbered branch. The base can read executables in your Downloads directory.

```bash
flatpak remote-ls --arch=aarch64 --app --columns=application,branch wine-flatpak
read -r -p "SDK branch to install: " sdk
flatpak install wine-flatpak "io.github.jokujossai.wine.base//$sdk" "io.github.jokujossai.wine.Version.wine-10-arm64//$sdk"
flatpak run --branch="$sdk" io.github.jokujossai.wine.base "$HOME/Downloads/example-arm64.exe"
```

For x86-64 Windows programs, close the Wine session, install FEX, then launch the program with the same base and prefix.

```bash
flatpak install wine-flatpak "io.github.jokujossai.wine.Emulation.FEX//$sdk"
flatpak run --branch="$sdk" io.github.jokujossai.wine.base "$HOME/Downloads/example-x64.exe"
```

The 32-bit Windows games, including Minesweeper, are packaged for x86_64 hosts.

## Building from Source

The [build configuration](flatpak-build.json) defines the inclusive range of annual SDK branches. Maintainers set `minSdk` and Renovate updates `maxSdk`. CI builds and publishes the base, extensions and game on each numbered branch.

From the checkout root, run `python3 scripts/flatpak-sdk.py plan` to see the matrix. The following commands build the newest branch. Pass a supported branch to `render` to build that version instead. Edit the source manifests in the checkout and re-render after changes.

### Build Components (in order)

```bash
cd "$(python3 scripts/flatpak-sdk.py render)"
# 1. Base runtime
cd base/io.github.jokujossai.wine.base
flatpak-builder --user --install --force-clean build io.github.jokujossai.wine.base.yml

# 2. Wine extension
cd ../../wine/io.github.jokujossai.wine.Version.wine-10
flatpak-builder --user --install --force-clean build io.github.jokujossai.wine.Version.wine-10.yml

# 3. (Optional) Gamescope extension
cd ../../extension/io.github.jokujossai.gamescope
flatpak-builder --user --install --force-clean build io.github.jokujossai.gamescope.yml
```

### Build and Run a Game

```bash
cd ../../game/io.github.jokujossai.wine.minesweeper
flatpak-builder --user --install --force-clean build io.github.jokujossai.wine.minesweeper.yml
flatpak run io.github.jokujossai.wine.minesweeper
```

## Game Configuration

Games use `/app/config.ini`:

```ini
exe=/app/share/game/game.exe
installer=/app/share/game/setup.exe
windows_version=winxp
output_width=800
output_height=600
use_gamescope=1
```

## Environment Variables

- `USE_GAMESCOPE=0` - Disable gamescope
- `WINEDEBUG=+all` - Enable Wine debug output
- `WINE_VERSION=wine-10` - Select Wine version

## Troubleshooting

```bash
# Check components installed
flatpak list | grep io.github.jokujossai

# Debug mode
flatpak run --env=WINEDEBUG=+all io.github.jokujossai.wine.{game}

# Shell access
flatpak run --devel --command=bash io.github.jokujossai.wine.{game}

# Reset Wine prefix (preserves game saves if backup script exists)
flatpak run io.github.jokujossai.wine.{game} --reset
```

## License

MIT License for packaging scripts. See LICENSE for bundled component licenses.

Base manifest structure derived from [org.winehq.Wine](https://github.com/flathub/org.winehq.Wine).
