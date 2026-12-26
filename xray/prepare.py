"""Build the core and node catalog locally. No subscription URL is stored."""
import base64
import getpass
import gzip
import warnings
import hashlib
import io
import json
import os
from pathlib import Path
import re
import sys
import urllib.parse as url
import urllib.request as web
import uuid
import zipfile

VERSION = 'v26.12.22'
SHA = 'e3cc6a228c80c19083cb5a4499d84c060bfa27f8273af22ef88a74ca0aa3cfe6'
ASSET = f'https://github.com/XTLS/Xray-core/releases/download/{VERSION}/Xray-linux-arm32-v7a.zip'


def core():
    with web.urlopen(ASSET, timeout=60) as response:
        data = response.read(20000000)
    if hashlib.sha256(data).hexdigest() != SHA:
        raise ValueError('checksum')
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        engine = archive.read('xray')
    print('SHA256 xray:', hashlib.sha256(engine).hexdigest())
    Path('xray.gz').write_bytes(gzip.compress(engine, compresslevel=6, mtime=0))


def subscription(link):
    if link.startswith('happ://add/'):
        link = link[len('happ://add/'):]
        if link.startswith('https%'):
            link = url.unquote(link)
    if not re.fullmatch(r'https://sub\.vless\.biz/[^\s#\\]+', link):
        raise ValueError('url')
    # Never forward a bearer URL to a redirect destination.
    opener = web.build_opener(NoRedirect)
    with opener.open(link, timeout=20) as r:
        if r.status != 200:
            raise ValueError('status')
        return r.read(524289)


class NoRedirect(web.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def host(value):
    if not value or len(value) > 253 or not all(
        re.fullmatch('[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?', x)
        for x in value.split('.')
    ):
        raise ValueError('host')
    return value


def node(line):
    u = url.urlsplit(line)
    q = dict(url.parse_qsl(u.query, max_num_fields=40))
    net, sec = q.get('type', 'tcp'), q.get('security')
    if (u.scheme != 'vless' or u.password or not u.port or sec not in ('tls','reality')
            or net not in ('tcp','raw','ws','grpc') or q.get('encryption','none') != 'none'
            or q.get('headerType','none') != 'none' or q.get('allowInsecure','0') not in ('0','false')
            or q.get('flow','') not in ('','xtls-rprx-vision')):
        raise ValueError('unsupported')
    server = host(u.hostname)
    settings = dict(address=server, port=u.port, id=str(uuid.UUID(u.username or '')),
                    encryption='none', flow=q.get('flow',''))
    tls = dict(serverName=host(q.get('sni') or server), fingerprint=q.get('fp') or 'chrome')
    if sec == 'reality':
        key, sid = q.get('pbk',''), q.get('sid','')
        if not re.fullmatch('[A-Za-z0-9_-]{43}',key) or not re.fullmatch('(?:[a-fA-F0-9]{2}){0,8}',sid):
            raise ValueError('reality')
        tls.update(publicKey=key, shortId=sid)
    if q.get('alpn'):
        tls['alpn'] = q['alpn'].split(',')
    stream = {'network':net,'security':sec,sec+'Settings':tls}
    if net == 'ws':
        stream['wsSettings'] = dict(path=q.get('path') or '/',host=host(q.get('host') or tls['serverName']))
    if net == 'grpc':
        stream['grpcSettings'] = dict(serviceName=q.get('serviceName',''),multiMode=q.get('mode')=='multi')
    outbound = dict(protocol='vless', tag='vpn', settings=settings, streamSettings=stream)
    label = ''.join(c for c in url.unquote(u.fragment) if c.isprintable())[:60] or server
    return dict(label=label, key=hashlib.sha256(json.dumps(outbound,sort_keys=True).encode()).hexdigest(),
                outbound=outbound)


def parse(data):
    if len(data)>524288:
        raise ValueError('size')
    text = data.decode('utf-8-sig').strip()
    if '://' not in text:
        raw = ''.join(text.split())
        text = base64.b64decode(raw+'='*(-len(raw)%4),altchars=b'-_',validate=True).decode('utf8')
    nodes = {}
    skipped = 0
    for line in text.splitlines():
        try:
            item = node(line.strip())
            nodes[item['key']] = item
        except (ValueError,TypeError):
            skipped += 1
    if not nodes or len(nodes)>150:
        raise ValueError('catalog')
    print('VLESS:',len(nodes),'Пропущено:',skipped)
    return list(nodes.values())


if __name__ == '__main__':
    os.umask(0o077)
    warnings.simplefilter('error', getpass.GetPassWarning)
    try:
        if sys.argv[1:] == ['core']:
            core()
        else:
            data = (Path(sys.argv[1]).read_bytes() if len(sys.argv)==2 else
                    subscription(getpass.getpass('HTTPS-ссылка Happ (ввод скрыт): ').strip()))
            encoded = json.dumps(parse(data),ensure_ascii=False).encode()
            if len(encoded)>262144:
                raise ValueError('size')
            with open('nodes.new','xb') as f:
                f.write(encoded)
            os.replace('nodes.new','nodes.json')
    except Exception:
        sys.exit('Ошибка загрузки, проверки или формата. Каталог не обновлён. Используйте обычный список VLESS.')
