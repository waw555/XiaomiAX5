"""Build an incremental update against the exact published RU.01 files."""
import io
import tarfile
from pathlib import Path

here = Path(__file__).resolve().parent
base = here.parent
name = 'AX5-RA67-1.0.105.RU.02'
files = {p: (here/p).read_bytes() for p in
         ['optimize.sh', 'rotate.sh', 'game.sh', 'README.md']}
conf = (base/'rootfs/etc/syslog-ng.conf').read_bytes()
start = conf.index(b'filter f_miwifi_roam_log {')
end = conf.index(b'};', start)
# f_messages already delivers warnings and more severe events.
files['before/etc/syslog-ng.conf'] = conf
assert conf[end-2:end] == b';\n'
files['after/etc/syslog-ng.conf'] = (
    conf[:end-2] + b'\n        and not match("stadbStaStatsCollectIterateCB" value("MESSAGE"));\n'
    + conf[end:])
paths = []
for p in sorted((base/'translation_ru').rglob('*')):
    if not p.is_file():
        continue
    data = p.read_bytes()
    if b'1.0.105.RU.01' in data:
        path = str(p.relative_to(base/'translation_ru'))
        paths.append(path)
        files['before/'+path] = data
        files['after/'+path] = data.replace(b'1.0.105.RU.01', b'1.0.105.RU.02')
assert len(paths) == 7
files['paths'] = ('\n'.join(paths)+'\netc/syslog-ng.conf\netc/crontabs/root\n').encode()
with tarfile.open(base/(name+'.tar.gz'), 'w:gz', format=tarfile.GNU_FORMAT) as out:
    for path, data in files.items():
        info = tarfile.TarInfo(name+'/'+path)
        info.size = len(data)
        out.addfile(info, io.BytesIO(data))
