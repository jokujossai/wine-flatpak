"""Prepare a small base app with the project's FEX extension point and launcher."""

import json
import shutil
import sys
from pathlib import Path

import yaml


rendered, fixture = map(Path, sys.argv[1:])
base_id = "io.github.jokujossai.wine.base"
base_dir = rendered / "base" / base_id
base = yaml.safe_load((base_dir / f"{base_id}.yml").read_text())
fex_id = "io.github.jokujossai.wine.Emulation.FEX"
extension = base["add-extensions"][fex_id]

shutil.copy(rendered / "arm64" / fex_id / f"{fex_id}.yml", fixture / "fex.yml")
for name in ("arm64-fex.yml", "wine-arm64"):
    shutil.copy(base_dir / name, fixture / name)

manifest = {
    key: base[key] for key in ("id", "default-branch", "sdk", "runtime", "runtime-version")
}
manifest.update({
    "command": "wine-arm64",
    "finish-args": ["--env=WINEPREFIX=/var/data/wine", "--allow=devel"],
    "add-extensions": {fex_id: extension},
    "separate-locales": False,
    "appstream-compose": False,
    "build-options": {"no-debuginfo": True},
    "modules": [
        "arm64-fex.yml",
        {
            "name": "tested-arm64x-wine",
            "buildsystem": "simple",
            "sources": [{"type": "dir", "path": "files"}],
            "build-commands": [
                "cp -a wine tests /app/",
                f"mkdir -p /app/{extension['directory']}",
            ],
        },
    ],
})
(fixture / "base.json").write_text(json.dumps(manifest, indent=2))
