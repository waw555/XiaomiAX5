"""Run with python3 test.py. Set AX_LUA and AX_CORE for integration tests."""
import base64
import json
import os
from pathlib import Path
import shlex
import subprocess
import tempfile
import unittest

import prepare

BASE = 'vless://12345678-1234-4234-8234-123456789012@example.org:443?'
OPTIONS = ['security=reality&flow=xtls-rprx-vision&pbk=JXqZ3z8wr8dzKuU2glCG0pkEZYU2A6Q4q4iI2y1G3mI&sid=abcd',
           'security=tls&type=ws&path=%2Fa', 'security=tls&type=grpc&serviceName=test','security=tls&type=tcp']


class Tests(unittest.TestCase):
    def test_formats(self):
        data = (BASE+OPTIONS[0]+'#Test%20One').encode()
        self.assertEqual(prepare.parse(data),prepare.parse(base64.urlsafe_b64encode(data).rstrip(b'=')))
        self.assertEqual(prepare.parse(data)[0]['label'],'Test One')

    def test_reject(self):
        for text in ['happ://crypt/test','<html>login</html>',BASE+'security=none', BASE+'security=tls&allowInsecure=1']:
            with self.assertRaises(ValueError):
                prepare.parse(text.encode())
        with self.assertRaises(ValueError):
            prepare.subscription('https://sub.vless.biz.example.org/test')

    @unittest.skipUnless(os.getenv('AX_LUA') and os.getenv('AX_CORE'),'needs Lua 5.1 + cjson and Xray')
    def test_config(self):
        lua=shlex.split(os.environ['AX_LUA'])
        core=shlex.split(os.environ['AX_CORE'])
        with tempfile.TemporaryDirectory() as tmp:
            for opt in OPTIONS:
                node=prepare.node(BASE+opt)
                for mode in ('domains','web'):
                    config=subprocess.check_output(lua+['-e',"""
local m=dofile('router/policy.lua')
local j=require('cjson')
local node=j.decode(io.read('*a'))
local p={mode='%s',key=node.key,macs={'02:01:02:03:04:05'},domains='Example.org'}
local cfg,out=m.validate(p,{node})
io.write(j.encode(m.config(cfg,out,'127.0.0.1')))
p.macs={'invalid'}
assert(not pcall(m.validate,p,{node}))
"""%mode],input=json.dumps(node).encode())
                    obj=json.loads(config)
                    if mode=='domains':
                        self.assertEqual(obj['routing']['rules'][0]['domain'],['domain:example.org'])
                    filename=Path(tmp)/'test.json'
                    filename.write_bytes(config)
                    subprocess.run(core+['run','-test','-config',str(filename)],check=True,stdout=subprocess.DEVNULL)


if __name__=='__main__':
    unittest.main()
