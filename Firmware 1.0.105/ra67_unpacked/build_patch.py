"""Build the Russian UI patch without touching the firmware tree."""
import io
from pathlib import Path
import subprocess
import sys
import tarfile

base = Path(__file__).resolve().parent
subprocess.run([sys.executable, base / "check_translation.py"], check=True)
version = (base / "VERSION").read_text().strip()
name = f"AX5-RA67-{version}"
overlay = base / "translation_ru"
paths = sorted(p.relative_to(overlay) for p in overlay.rglob("*") if p.is_file())
files = ["VERSION", "patch.sh", "TRANSLATION_RU.md"]
footer = "usr/lib/lua/luci/view/web/inc/footer.htm"
files.append("xqrepack.htm")
# Allow an in-place update from the exact previous RU.01 Wi-Fi template.
wifi = overlay / "usr/lib/lua/luci/view/web/setting/wifi.htm"
files.append("previous-wifi.htm")
manifest = []
for path in paths:
    replace = (base / "original" / path).is_file()
    if replace:
        files.append(f"original/{path}")
    files.append(f"translation_ru/{path}")
    manifest.append(f"{'replace' if replace else 'add'} {path}\n")

with tarfile.open(base / f"{name}.tar.gz", "w:gz", format=tarfile.GNU_FORMAT) as tar:
    for member in files + ["files.txt"]:
        if member == "files.txt":
            data = "".join(manifest).encode()
        elif member == "previous-wifi.htm":
            text = wifi.read_text(encoding="utf-8")
            start = text.index("var message = rsp.msg;", text.index('"miscan_switch"'))
            end = text.index("var msg = StringH.encode4Html(message);", start)
            data = (text[:start] + "var msg = StringH.encode4Html( rsp.msg );"
                    + text[text.index("\n", end):]).encode()
        elif member == "xqrepack.htm":
            data = (base / "original" / footer).read_bytes().replace(
                b"<%=romVersion%> ", b"<%=romVersion%> xqrepack ", 1)
        else:
            data = (base / member).read_bytes()
        info = tarfile.TarInfo(f"{name}/{member}")
        info.size = len(data)
        tar.addfile(info, io.BytesIO(data))
print(name, len(paths))
