"""Package an explicit allowlist. Never include a user's catalog or binary."""
from zipfile import ZipFile, ZIP_DEFLATED
from pathlib import Path
base = Path(__file__).resolve().parent
with ZipFile(base/'AX5-Xray-preview-02.zip','w',ZIP_DEFLATED) as z:
    for name in ('README.md','prepare.py','test.py','router/install.sh','router/service',
                 'router/policy.lua','router/panel.htm','router/render.lua','router/watch.sh'):
        z.write(base/name,name)
