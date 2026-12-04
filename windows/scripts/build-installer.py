"""Wrap the project's Windows portable ZIP in a per-user NSIS installer."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile

windows = Path(__file__).resolve().parents[1]
dist = windows.parent / "dist"
package = json.loads((windows / "package.json").read_text(encoding="utf-8"))
name, version = package["productName"], package["version"]
slug = name.replace(" ", "-")
target = dist / f"{slug}-{version}-Windows-x64-Setup.exe"
compiler = shutil.which("makensis") or shutil.which("makensis.exe")
if not compiler:
    raise SystemExit("Install NSIS 3 and add makensis to PATH.")
prefix = "/" if os.name == "nt" else "-"
with tempfile.TemporaryDirectory() as temp:
    staging = Path(temp).resolve()
    with zipfile.ZipFile(dist / f"{slug}-{version}-windows-x64.zip") as archive:
        for entry in archive.infolist():
            dest = (staging / entry.filename).resolve()
            if not dest.is_relative_to(staging / name):
                raise ValueError(f"Unexpected ZIP entry: {entry.filename}")
        archive.extractall(staging)
    payload = staging / name
    if not (payload / f"{name}.exe").is_file():
        raise ValueError("Missing application executable.")
    lines = []
    for item in sorted(payload.rglob("*"), key=lambda p: -len(p.parts)):
        relative = str(item.relative_to(payload)).replace("/", "\\").replace("$", "$$")
        command = "RMDir" if item.is_dir() else "Delete"
        lines.append(f'{command} "$INSTDIR\\{relative}"')
    manifest = staging / "uninstall.nsh"
    manifest.write_text("\n".join(lines), encoding="utf-8-sig")
    output = staging / "setup.exe"
    defines = {"PRODUCT": name, "VERSION": version, "PAYLOAD": payload, "MANIFEST": manifest, "OUTPUT": output}
    subprocess.run([compiler, prefix+"V2", *[prefix+f"D{k}={v}" for k, v in defines.items()],
                    str(windows / "scripts" / "installer.nsi")], check=True)
    shutil.copyfile(output, target)
print(target)
