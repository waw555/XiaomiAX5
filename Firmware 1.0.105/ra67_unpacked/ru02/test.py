"""Run without router privileges, against the actual distribution archive."""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess
import tarfile
import shutil

base = Path(__file__).resolve().parent.parent
name = 'AX5-RA67-1.0.105.RU.02'
with TemporaryDirectory() as work:
    package = Path(work)/name
    with tarfile.open(base/(name+'.tar.gz')) as tar:
        tar.extractall(work, filter='data')
    for script in package.glob('*.sh'):
        subprocess.run(['sh','-n',script],check=True)
    for empty in (True, False):
        root = Path(work)/str(empty)
        (root/'tmp').mkdir(parents=True)
        for path in (package/'paths').read_text().splitlines()+['usr/share/xiaoqiang/xiaoqiang_version']:
            src = base/('rootfs' if path.startswith('etc/') or 'xiaoqiang_version' in path else 'translation_ru')/path
            (root/path).parent.mkdir(exist_ok=True,parents=True)
            shutil.copyfile(src,root/path)
        cron = root/'etc/crontabs/root'
        cron.write_text('0 1 * * * /bin/true\n15 3,4,5 * * * /usr/sbin/otapredownload >/dev/null 2>&1\n')
        ota = root/'usr/sbin/otapredownload'
        ota.parent.mkdir()
        ota.write_text('' if empty else 'original')
        def run(action, success=True):
            result = subprocess.run(['sh',package/'optimize.sh',action,root],capture_output=True)
            assert (result.returncode==0)==success, result
            return result.stdout
        def snapshot():
            return {p:p.read_bytes() for p in root.rglob('*') if p.is_file() and 'ax5-ru02' not in p.parts}
        original = snapshot()
        run('check')
        assert snapshot()==original
        run('install')
        assert b'9/9' in run('status')
        assert ('# RU.02 empty OTA:' in cron.read_text()) == empty
        assert '3,4,5' in cron.read_text() and 'rotate.sh' in cron.read_text()
        assert 'stadbStaStatsCollectIterateCB' in (root/'etc/syslog-ng.conf').read_text()
        installed = snapshot()
        run('install')
        assert snapshot()==installed
        cron.write_text('custom\n')
        run('rollback',False)
        assert cron.read_text()=='custom\n'
        cron.write_bytes(installed[cron])
        run('rollback')
        assert snapshot()==original
        run('install')
        assert snapshot()==installed
        print('install / repeat / drift / rollback / reinstall OK, empty OTA:',empty)
    rotate = (package/'rotate.sh').read_text().replace('/tmp/',work+'/').replace('= 0:700','= "$(id -u):700"')
    log = Path(work)/'messages'
    for size in (100,1048576,6291456):
        log.write_bytes(b'x'*size)
        subprocess.run(['sh','-c',rotate],check=True)
        assert log.stat().st_size==(size if size<1048576 else 0)
        if size>=1048576:
            assert (Path(work)/'ax5-ru02-logs/previous').stat().st_size==524288
    print('rotation OK')
    # Simulate one associated console and two independent ICMP destinations.
    (Path(work)/'arp').write_text('192.168.1.25 0x1 0x2 aa:bb:cc:dd:ee:ff * br-lan\n')
    game = (package/'game.sh').read_text().replace('/proc/net/arp',work+'/arp')
    mocks = """
wlanconfig() {
    if [ "$1" = wl1 ]; then echo "aa:bb:cc:dd:ee:ff 1 6 72M 65M -50"; fi
}
ping() { echo "target $5"; }
"""
    result = subprocess.run(['sh','-c',mocks+game,'game','192.168.1.25'],capture_output=True,check=True)
    for expected in [b'wl1 channel 6',b'target 192.168.1.25',b'target 1.1.1.1']:
        assert expected in result.stdout, result
    print('game diagnostic mock OK')
