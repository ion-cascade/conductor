import json, os, select, socket, subprocess, sys, tempfile, threading, time, unittest
from pathlib import Path

FAKE = '''import json,sys,time,os
count=0
for line in sys.stdin:
 r=json.loads(line)
 if r['method']=='notifications/cancelled':
  open(os.environ['MARKER'],'a').write('cancel '+str(r['params']['requestId'])+'\\n')
 if 'id' not in r: continue
 count+=1
 if r['method']=='crash': sys.exit(3)
 if r['method']=='unicode':
  response={'jsonrpc':'2.0','id':r['id'],'result':'界'*5200000}
  sys.stdout.buffer.write((json.dumps(response,ensure_ascii=False)+'\\n').encode())
  sys.stdout.buffer.flush()
  continue
 if r['method']=='hold':
  open(os.environ['MARKER'],'a').write('hold\\n')
  end=time.monotonic()+10
  while not os.path.exists(os.environ['MARKER']+'.release') and time.monotonic()<end:
   time.sleep(.01)
 if r['method']=='wait_for_cancel':
  open(os.environ['MARKER'],'a').write('request '+str(r['id'])+'\\n')
 if r['method']=='write':
  open(os.environ['MARKER'],'a').write('write\\n')
 if r['method']=='slow':
  open(os.environ['MARKER'],'a').write('once\\n'); time.sleep(.3)
 if r['method']=='initialize': result={'protocolVersion':'2025-03-26','capabilities':{},'serverInfo':{'name':'fixture','version':'1'}}
 else: result={'count':count,'pid':os.getpid(),'value':r.get('params')}
 print(json.dumps({'jsonrpc':'2.0','id':r['id'],'result':result}),flush=True)
'''
class BrokerCase(unittest.TestCase):
 def server_command(self):
  return [sys.executable,str(Path(__file__).with_name('logic_bridge_server.py'))]
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory(prefix='lmp-'); self.root=Path(self.tmp.name)
  fake=self.root/'fake';fake.write_text('#!'+sys.executable+'\n'+FAKE);fake.chmod(0o700)
  self.env=dict(os.environ,LOGIC_MCP_BRIDGE_DIR=str(self.root),LOGIC_MCP_EXECUTABLE=str(fake),MARKER=str(self.root/'marker'))
  self.p=subprocess.Popen(self.server_command(),env=self.env,stdout=subprocess.PIPE,stderr=subprocess.PIPE)
  self.assertEqual(self.p.stdout.readline().strip(),b'shared bridge ready'); self.connections=[]
 def tearDown(self):
  for c,f in self.connections:f.close();c.close()
  self.p.terminate();self.p.communicate(timeout=8); self.tmp.cleanup()
 def connect(self,init=True):
  c=socket.socket(socket.AF_UNIX,socket.SOCK_STREAM);c.settimeout(4);c.connect(str(self.root/'bridge.sock'))
  f=c.makefile('rb');self.connections.append((c,f))
  if init:
   self.send(c,'initialize',1,dict(protocolVersion='2025-03-26',capabilities={},clientInfo=dict(name='test',version='1')))
   self.assertIn('result',self.recv(f))
  return c,f
 def send(self,c,m,i,p=None):c.sendall((json.dumps(dict(jsonrpc='2.0',method=m,id=i,params=p or {}))+'\n').encode())
 def recv(self,f):return json.loads(f.readline())
class BrokerTests(BrokerCase):
 def test_duplicate_start_preserves_live_socket_and_pid(self):
  pid_path = self.root / 'bridge.pid'
  socket_path = self.root / 'bridge.sock'
  before = socket_path.stat().st_ino
  self.assertEqual(int(pid_path.read_text()), self.p.pid)
  duplicate = subprocess.run(
   [sys.executable, str(Path(__file__).with_name('logic_bridge_server.py'))],
   env=self.env, capture_output=True, timeout=5)
  self.assertNotEqual(duplicate.returncode, 0)
  self.assertIn(b'another bridge already owns', duplicate.stderr)
  self.assertEqual(socket_path.stat().st_ino, before)
  self.assertEqual(int(pid_path.read_text()), self.p.pid)
  client, replies = self.connect()
  self.send(client, 'echo', 15)
  self.assertEqual(self.recv(replies)['id'], 15)
 def test_two_idle_clients_share_upstream_and_ids(self):
  a,fa=self.connect();b,fb=self.connect()
  self.send(a,'echo',2,{'a':1});self.send(b,'echo',2,{'b':2})
  ra=self.recv(fa);rb=self.recv(fb)
  self.assertEqual(ra['id'],rb['id']);self.assertEqual(ra['result']['pid'],rb['result']['pid'])
  self.assertEqual(ra['result']['value'],{'a':1});self.assertEqual(rb['result']['value'],{'b':2})
  # Client reader threads may enqueue in either order; IDs and payloads must
  # still reach the correct client and each request must execute exactly once.
  self.assertEqual(sorted([ra['result']['count'],rb['result']['count']]),[2,3])
 def test_disconnect_after_write_never_replays_and_next_client_recovers(self):
  a,fa=self.connect();b,fb=self.connect();self.send(a,'slow',2)
  deadline=time.monotonic()+2
  while not (self.root/'marker').exists() and time.monotonic()<deadline:time.sleep(.01)
  self.assertTrue((self.root/'marker').exists());a.shutdown(socket.SHUT_RDWR);fa.close();a.close()
  self.send(b,'echo',9);self.assertEqual(self.recv(fb)['id'],9)
  self.assertEqual((self.root/'marker').read_text(),'once\n')
 def test_idle_disconnect_and_reconnect(self):
  a,fa=self.connect();self.send(a,'echo',2);pid=self.recv(fa)['result']['pid']
  a.shutdown(socket.SHUT_RDWR);fa.close();a.close();b,fb=self.connect();self.send(b,'echo',2)
  self.assertEqual(self.recv(fb)['result']['pid'],pid)
 def test_preinit_and_invalid_requests_are_explicit(self):
  a,fa=self.connect(False);self.send(a,'echo',2);self.assertIn('error',self.recv(fa))
  a.sendall(b'[]\n');self.assertEqual(self.recv(fa)['error']['code'],-32600)
 def test_protocol_mismatch_refuses_without_new_upstream(self):
  a,fa=self.connect();b,fb=self.connect(False);self.send(b,'initialize',1,{'protocolVersion':'wrong'})
  self.assertEqual(self.recv(fb)['error']['code'],-32602)
 def test_queued_cancel_is_never_sent_to_upstream(self):
  a,fa=self.connect();b,fb=self.connect();self.send(a,'slow',2)
  deadline=time.monotonic()+2
  while not (self.root/'marker').exists() and time.monotonic()<deadline:time.sleep(.01)
  self.send(b,'echo',2,{'should_not_run':True})
  b.sendall((json.dumps(dict(jsonrpc='2.0',method='notifications/cancelled',params={'requestId':2}))+'\n').encode())
  self.assertIn('result',self.recv(fa));self.assertEqual(self.recv(fb)['error']['code'],-32800)
  self.send(b,'echo',3);self.assertEqual(self.recv(fb)['result']['count'],3)
 def test_upstream_failure_closes_clients_without_replay(self):
  a,fa=self.connect();self.send(a,'crash',2);self.assertEqual(fa.readline(),b'')
  self.p.wait(timeout=4)
  self.assertFalse((self.root / 'bridge.pid').exists())
  self.assertFalse((self.root / 'bridge.sock').exists())
class RelayTests(unittest.TestCase):
 def test_startup_wait_happens_before_any_protocol_bytes_are_sent(self):
  with tempfile.TemporaryDirectory(prefix='lmr-') as directory:
   seen=[]
   def server():
    time.sleep(.2)
    listener=socket.socket(socket.AF_UNIX,socket.SOCK_STREAM)
    listener.bind(str(Path(directory)/'bridge.sock'));listener.listen(1);listener.settimeout(3)
    c,_=listener.accept();c.settimeout(3);data=b''
    while True:
     chunk=c.recv(1024)
     if not chunk:break
     data+=chunk
    seen.append(data);c.sendall(b'world\n');c.close();listener.close()
   thread=threading.Thread(target=server);thread.start()
   p=subprocess.Popen([sys.executable,str(Path(__file__).with_name('logic_bridge_relay.py'))],env=dict(os.environ,LOGIC_MCP_BRIDGE_DIR=directory),stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE)
   out,err=p.communicate(b'hello\n',timeout=5);thread.join(4)
   self.assertEqual((p.returncode,out,err),(0,b'world\n',b''));self.assertEqual(seen,[b'hello\n'])


INIT = dict(jsonrpc='2.0', method='initialize', id='handshake',
            params=dict(protocolVersion='2025-03-26', capabilities={},
                        clientInfo=dict(name='test', version='1')))
FRAME = (json.dumps(INIT)+'\n').encode()


class RelayCase(BrokerCase):
    def relay(self):
        process = subprocess.Popen(
            [sys.executable, str(Path(__file__).with_name('logic_bridge_relay.py'))],
            env=self.env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)

        def close():
            if process.poll() is None: process.terminate()
            process.communicate(timeout=3)

        self.addCleanup(close)
        return process

    def handshake(self):
        process = self.relay()
        process.stdin.write(FRAME)
        process.stdin.flush()
        self.assertTrue(select.select([process.stdout], [], [], 3)[0])
        self.assertIn('result', self.recv(process.stdout))
        return process


class ConnectionTests(RelayCase):
    def test_piped_initialize_waits_for_response_and_cached_reconnect(self):
        for _ in range(2):
            process = self.relay()
            out, err = process.communicate(FRAME, timeout=4)
            self.assertEqual((process.returncode, err), (0, b''))
            reply = json.loads(out)
            self.assertEqual(reply['id'], INIT['id'])
            self.assertIn('result', reply)
        client, replies = self.connect()
        self.send(client, 'echo', 4)
        self.assertEqual(self.recv(replies)['result']['count'], 2)

    def test_large_unicode_response_includes_restored_client_id(self):
        # A 15.6 MB UTF-8 result plus a 1.5 MB client ID exceeds the native
        # limit after ID restoration, even without JSON's ASCII escaping.
        process = self.handshake()
        ident = 'é' * 750000
        request = dict(jsonrpc='2.0', id=ident, method='unicode')
        process.stdin.write((json.dumps(request, ensure_ascii=False)+'\n').encode())
        process.stdin.flush()
        self.assertTrue(select.select([process.stdout], [], [], 30)[0])
        line = process.stdout.readline()
        self.assertTrue(line.endswith(b'\n'))
        reply = json.loads(line)
        self.assertTrue(reply['id'] == ident)
        self.assertTrue(reply['result'] == '界' * 5200000)
        out, err = process.communicate(timeout=3)
        self.assertEqual((process.returncode, out, err), (0, b'', b''))

    def test_malformed_initialization_cannot_disable_new_connections(self):
        for _ in range(2):
            client, replies = self.connect(False)
            for params in [None, [], 'wrong', {}, dict(protocolVersion=None)]:
                client.sendall((json.dumps(dict(INIT, params=params))+'\n').encode())
                self.assertEqual(self.recv(replies)['error']['code'], -32602)
            client.sendall(b'{"method":"notifications/cancelled","params":null}\n')
            client.sendall(FRAME)
            self.assertIn('result', self.recv(replies))
        client, replies = self.connect()
        self.send(client, 'echo', 8)
        self.assertEqual(self.recv(replies)['result']['count'], 2)

    def test_capacity_returns_matching_refusal_and_keeps_recent_clients(self):
        clients = [self.connect() for _ in range(16)]
        process = self.relay()
        out, _ = process.communicate(FRAME, timeout=3)
        reply = json.loads(out)
        self.assertEqual(reply['id'], INIT['id'])
        self.assertEqual(reply['error']['code'], -32001)
        self.assertIn('connections are in use', reply['error']['message'])
        for client, replies in clients:
            self.send(client, 'echo', 1)
            self.assertIn('result', self.recv(replies))

    def test_eof_with_an_unanswered_handshake_is_nonzero(self):
        # Exercise the relay with the old broker's silent capacity behavior.
        with tempfile.TemporaryDirectory(prefix='lmr-') as root:
            self.env['LOGIC_MCP_BRIDGE_DIR'] = root
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as listener:
                listener.bind(str(Path(root) / 'bridge.sock'))
                listener.listen(1)
                listener.settimeout(3)
                client = self.relay()
                client.stdin.write(FRAME)
                client.stdin.close()
                client.stdin = None
                peer, _ = listener.accept()
                with peer:
                    peer.settimeout(3)
                    with peer.makefile('rb') as requests:
                        self.assertEqual(requests.read(), FRAME)
                out, err = client.communicate(timeout=3)
                self.assertNotEqual(client.returncode, 0)
                self.assertEqual(out, b'')
                self.assertIn(b'Reconnect', err)
                self.assertFalse(select.select([listener], [], [], 0)[0])

    def test_upstream_exit_is_not_silent_or_retried_by_relay(self):
        process = self.handshake()
        process.stdin.write(b'{"jsonrpc":"2.0","id":3,"method":"crash"}\n')
        process.stdin.flush()
        self.assertNotEqual(process.wait(timeout=3), 0)
        out, err = process.communicate(timeout=3)
        self.assertEqual(out, b'')
        self.assertIn(b'check the project', err)
        self.p.wait(timeout=3)


class PressureCase(RelayCase):
    frame_timeout = 8

    def server_command(self):
        # Keep the production limit. Accelerate the idle period and, for
        # the stalled-frame case, the inter-fragment deadline.
        code = ('import logic_bridge_server as bridge; '
                'bridge.IDLE_RECLAIM_SECONDS = .35; '
                f'bridge.FRAME_TIMEOUT = {self.frame_timeout}; bridge.main()')
        self.env['PYTHONPATH'] = str(Path(__file__).resolve().parent)
        return [sys.executable, '-c', code]

    def start_hold(self):
        client, replies = self.connect()
        self.send(client, 'hold', 6)
        deadline = time.monotonic() + 2
        while not (self.root / 'marker').exists() and time.monotonic() < deadline:
            time.sleep(.01)
        self.assertTrue((self.root / 'marker').exists())
        return replies


class StalledFrameTests(PressureCase):
    frame_timeout = .1

    def test_stalled_fragment_does_not_discard_an_earlier_queued_write(self):
        active = self.start_hold()
        queued, waiting = self.connect()
        self.send(queued, 'write', 7)
        queued.sendall(b'[]\n{')
        self.assertEqual(self.recv(waiting)['error']['code'], -32600)
        time.sleep(.35)
        (self.root / 'marker.release').touch()
        self.assertEqual(self.recv(active)['id'], 6)
        self.assertEqual(self.recv(waiting)['id'], 7)
        self.assertEqual(waiting.readline(), b'')
        self.assertEqual((self.root / 'marker').read_text(), 'hold\nwrite\n')


class CancellationTests(PressureCase):
    @staticmethod
    def cancel(client, ident):
        client.sendall((json.dumps(dict(jsonrpc='2.0', method='notifications/cancelled',
                                        params={'requestId': ident})) + '\n').encode())

    def test_unrelated_cancellations_cannot_crowd_out_a_queued_write_cancel(self):
        active = self.start_hold()
        client, replies = self.connect()
        for ident in range(64):
            self.cancel(client, ident)
        self.send(client, 'write', 100)
        self.cancel(client, 100)
        # The reader processes messages in order. This reply proves that
        # the cancellation arrived before the worker was allowed to proceed.
        client.sendall(b'[]\n')
        self.assertEqual(self.recv(replies)['error']['code'], -32600)
        (self.root / 'marker.release').touch()
        self.assertEqual(self.recv(active)['id'], 6)
        result = self.recv(replies)
        self.assertEqual((self.root / 'marker').read_text(), 'hold\n')
        self.assertEqual(result['error']['code'], -32800)

    def test_cancellation_and_duplicate_ids_are_scoped_to_one_connection(self):
        active = self.start_hold()
        client, replies = self.connect()
        peer, other = self.connect()
        self.send(client, 'write', 10)
        self.cancel(client, 10)
        self.send(client, 'write', 10)
        self.assertEqual(self.recv(replies)['error']['code'], -32600)
        self.send(peer, 'echo', 10)
        (self.root / 'marker.release').touch()
        self.assertEqual(self.recv(active)['id'], 6)
        self.assertEqual(self.recv(replies)['error']['code'], -32800)
        self.assertIn('result', self.recv(other))
        self.assertEqual((self.root / 'marker').read_text(), 'hold\n')

    def test_unknown_cancel_never_targets_a_future_request(self):
        client, replies = self.connect()
        self.cancel(client, 'next')
        self.send(client, 'echo', 'next')
        self.assertIn('result', self.recv(replies))


class ActiveCancellationTests(BrokerCase):
    def server_command(self):
        # Pause immediately before the first upstream byte. Wait until the
        # client reader has actually tried to forward the cancellation.
        code = """
import os, threading
from pathlib import Path
import logic_bridge_server as bridge
ready = Path(os.environ['MARKER'] + '.ready')
attempt = threading.Event()
class Paused(bridge.Broker):
    def _write_upstream(self, obj):
        if obj.get('method') == 'wait_for_cancel':
            ready.touch()
            if not attempt.wait(3):
                raise ValueError('cancellation never reached the writer')
        super()._write_upstream(obj)

    def send(self, obj):
        if obj.get('method') == 'notifications/cancelled':
            attempt.set()
        super().send(obj)
bridge.Broker = Paused
bridge.main()
"""
        self.env['PYTHONPATH'] = str(Path(__file__).resolve().parent)
        return [sys.executable, '-c', code]

    def test_active_cancel_follows_request_and_uses_its_upstream_id(self):
        client, replies = self.connect()
        self.send(client, 'wait_for_cancel', 'original')
        deadline = time.monotonic() + 2
        while not (self.root / 'marker.ready').exists() and time.monotonic() < deadline:
            time.sleep(.01)
        self.assertTrue((self.root / 'marker.ready').exists())
        CancellationTests.cancel(client, 'original')
        self.assertEqual(self.recv(replies)['id'], 'original')
        # Process another frame so both preceding messages must have arrived.
        self.send(client, 'echo', 3)
        self.assertEqual(self.recv(replies)['id'], 3)
        written, cancelled = (self.root / 'marker').read_text().splitlines()
        self.assertRegex(written, r'^request broker_[0-9]+$')
        self.assertEqual(cancelled, 'cancel ' + written.split()[1])


class PressureTests(PressureCase):
    def test_pressure_evicts_only_oldest_idle_clients(self):
        active = self.start_hold()
        queued, waiting = self.connect()
        self.send(queued, 'write', 7)
        # An immediate parse error proves the preceding request was queued.
        queued.sendall(b'[]\n')
        self.assertEqual(self.recv(waiting)['error']['code'], -32600)
        partial = self.handshake()
        partial.stdin.write(b'[]\n{"jsonrpc":')
        partial.stdin.flush()
        self.assertTrue(select.select([partial.stdout], [], [], 2)[0])
        self.assertEqual(self.recv(partial.stdout)['error']['code'], -32600)

        oldest = self.handshake()
        idle = [self.connect() for _ in range(12)]
        time.sleep(.45)
        # 17th through 20th clients use the real relay and handshake while
        # the single upstream remains blocked in its first action.
        fresh = [self.handshake() for _ in range(4)]
        self.assertNotEqual(oldest.wait(timeout=3), 0)
        out, err = oldest.communicate(timeout=3)
        self.assertEqual(out, b'')
        self.assertIn(b'Reconnect', err)
        for _, replies in idle[:3]:
            self.assertEqual(replies.readline(), b'')
        partial.stdin.write(b'"2.0","method":"echo","id":8}\n')
        partial.stdin.flush()
        (self.root / 'marker.release').touch()
        self.assertEqual(self.recv(active)['id'], 6)
        self.assertEqual(self.recv(waiting)['id'], 7)
        self.assertTrue(select.select([partial.stdout], [], [], 2)[0])
        self.assertEqual(self.recv(partial.stdout)['id'], 8)
        self.assertEqual((self.root / 'marker').read_text(), 'hold\nwrite\n')
        for client in fresh:
            client.stdin.write(b'{"jsonrpc":"2.0","method":"echo","id":10}\n')
            client.stdin.flush()
            self.assertTrue(select.select([client.stdout], [], [], 2)[0])
            self.assertEqual(self.recv(client.stdout)['id'], 10)

    def test_disconnect_abandons_queued_write_before_dispatch(self):
        active = self.start_hold()
        queued, waiting = self.connect()
        self.send(queued, 'write', 7)
        queued.sendall(b'[]\n')
        self.assertEqual(self.recv(waiting)['error']['code'], -32600)
        queued.shutdown(socket.SHUT_RDWR)
        waiting.close()
        queued.close()
        next_client, replies = self.connect()
        self.send(next_client, 'echo', 8)
        (self.root / 'marker.release').touch()
        self.assertEqual(self.recv(active)['id'], 6)
        self.assertEqual(self.recv(replies)['result']['count'], 3)
        self.assertEqual((self.root / 'marker').read_text(), 'hold\n')


if __name__ == '__main__':
    unittest.main()
