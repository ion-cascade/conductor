#!/usr/bin/env python3
"""Owner-only multi-client MCP broker with one serialized upstream Logic session.

A disconnected client never cancels or replays an attempted UI action. Upstream
failure closes clients; reconnect must acquire fresh references in a new session.
"""
import fcntl, json, os, queue, select, signal, socket, stat, subprocess, sys, tempfile, threading, time
from pathlib import Path

MAX_LINE = 2 * 1024 * 1024
MAX_UPSTREAM_LINE = 8 * MAX_LINE
# A broker reply restores the client's ID, then serializes compact ASCII
# JSON. UTF-8 text can triple in size as escapes. Reserve additional space
# for normalized numbers without enlarging either input limit.
MAX_WIRE_LINE = 4 * (MAX_UPSTREAM_LINE + MAX_LINE)
MAX_CLIENTS = 16
IDLE_RECLAIM_SECONDS = 300
FRAME_TIMEOUT = 8
DRAIN_TIMEOUT = 8
CAPACITY_MESSAGE = 'All bridge connections are in use. Close an idle client and reconnect.'

class Broker:
    def __init__(self, child):
        self.child = child
        self.requests = queue.Queue(maxsize=64)
        self.responses = queue.Queue(maxsize=64)
        self.clients = {}
        self.lock = threading.RLock()
        self.input_lock = threading.Lock()
        self.refusals = threading.BoundedSemaphore(2)
        self.active = None
        self.initialization = None
        self.stopped = threading.Event()
        threading.Thread(target=self.read_upstream, daemon=True).start()
        threading.Thread(target=self.dispatch, daemon=True).start()

    def drop(self, conn):
        with self.lock:
            state = self.clients.pop(conn, None)
            if state is not None: state['drained'].set()
        try: conn.shutdown(socket.SHUT_RDWR)
        except OSError: pass
        conn.close()

    def emit(self, conn, obj):
        with self.lock: state = self.clients.get(conn)
        if state is None: return
        try:
            with state['write_lock']:
                data = memoryview((json.dumps(obj, separators=(',', ':'))+'\n').encode())
                if len(data) > MAX_WIRE_LINE: raise ValueError('bridge response too large')
                deadline = time.monotonic()+5
                while data:
                    remaining = deadline-time.monotonic()
                    if remaining <= 0 or not select.select([], [conn], [], remaining)[1]:
                        raise OSError('client did not drain its response')
                    try: sent = conn.send(data, socket.MSG_DONTWAIT)
                    except BlockingIOError: continue
                    if sent == 0: raise OSError('client closed')
                    data = data[sent:]
        except (OSError, ValueError): self.drop(conn)

    def error(self, conn, ident, message, code=-32001):
        self.emit(conn, dict(jsonrpc='2.0', id=ident, error=dict(code=code, message=message)))

    def send(self, obj):
        with self.input_lock:
            self._write_upstream(obj)

    def _write_upstream(self, obj):
        data = memoryview((json.dumps(obj, separators=(',', ':'))+'\n').encode())
        while data:
            sent = self.child.stdin.write(data)
            if not sent: raise OSError('upstream stdin closed')
            data = data[sent:]
        self.child.stdin.flush()

    def read_upstream(self):
        try:
            while not self.stopped.is_set():
                line = self.child.stdout.readline(MAX_UPSTREAM_LINE + 1)
                if not line: break
                if len(line) > MAX_UPSTREAM_LINE: raise ValueError('upstream response too large')
                if not line.strip(): continue
                obj = json.loads(line)
                if not isinstance(obj, dict): raise ValueError('invalid upstream message')
                if 'method' in obj:
                    if 'id' in obj:
                        self.send(dict(jsonrpc='2.0', id=obj['id'], error=dict(code=-32601, message='bridge advertises no client callbacks')))
                    else:
                        with self.lock: peers = [c for c,s in self.clients.items() if s['initialized']]
                        for peer in peers: self.emit(peer, obj)
                else: self.responses.put(obj, timeout=5)
        except (OSError, ValueError, queue.Full): pass
        finally: self.close()

    def cached_initialize(self, conn, request):
        with self.lock:
            if self.initialization is None: return False
            protocol, result = self.initialization
            matches = request['params']['protocolVersion'] == protocol
            if matches and conn in self.clients:
                self.clients[conn]['initialized'] = True
        if matches:
            self.emit(conn, dict(result, id=request['id']))
        else:
            self.error(conn, request['id'], 'bridge protocol differs from active session', -32602)
        return True

    def dispatch(self):
        sequence = 0
        try:
            while not self.stopped.is_set():
                try: conn, request = self.requests.get(timeout=.25)
                except queue.Empty: continue
                sequence += 1
                try:
                    self.dispatch_one(conn, request, 'broker_'+str(sequence))
                finally:
                    with self.lock:
                        self.active = None
                        state = self.clients.get(conn)
                        if state is not None:
                            state['pending'] -= 1
                            state['idle_since'] = time.monotonic()
                            if not state['pending']: state['drained'].set()
        except (OSError, ValueError): pass
        finally: self.close()

    @staticmethod
    def disconnected(conn):
        # EOF can reach the kernel before the reader gets a turn. Check again
        # at dispatch without consuming any data belonging to the next frame.
        try: return not conn.recv(1, socket.MSG_PEEK | socket.MSG_DONTWAIT)
        except BlockingIOError: return False
        except OSError: return True

    def dispatch_one(self, conn, request, upstream_id):
        initialize = request['method'] == 'initialize'
        if initialize and self.cached_initialize(conn, request): return
        forwarded = dict(request, id=upstream_id)
        if initialize:
            forwarded['params'] = dict(request['params'], capabilities={})
        # Reserve the upstream writer before announcing an active request.
        # Its cancellation must never arrive ahead of the request itself.
        with self.input_lock:
            with self.lock:
                state = self.clients.get(conn)
                if state is None or self.stopped.is_set(): return
                cancelled = state['queued'].pop(request['id']) if not initialize else False
                # Half-close can drain a handshake or an already attempted action.
                # Never start a queued action after observing a disconnect.
                if not initialize and (state['eof'] or self.disconnected(conn)): cancelled = True
                if not cancelled: self.active = (conn, request['id'], upstream_id)
            if not cancelled:
                self._write_upstream(forwarded)
        if cancelled:
            self.error(conn, request['id'], 'request cancelled before dispatch; no action sent', -32800)
            return
        while not self.stopped.is_set():
            try: response = self.responses.get(timeout=.25)
            except queue.Empty: continue
            if response.get('id') != upstream_id: continue
            if initialize and 'result' in response:
                self.send(dict(jsonrpc='2.0', method='notifications/initialized'))
                with self.lock:
                    self.initialization = (request['params']['protocolVersion'], response)
                    if conn in self.clients: self.clients[conn]['initialized'] = True
            with self.lock: self.active = None
            self.emit(conn, dict(response, id=request['id']))
            return

    def receive(self, conn, state, line):
        try:
            request = json.loads(line)
            if not isinstance(request, dict) or not isinstance(request.get('method'), str): raise ValueError()
            if 'id' in request and type(request['id']) not in (int, str): raise ValueError()
        except (ValueError, RecursionError):
            self.error(conn, None, 'invalid JSON-RPC request', -32600)
            return
        method = request['method']
        params = request.get('params')
        if 'id' not in request:
            if method == 'notifications/cancelled' and isinstance(params, dict):
                ident = params.get('requestId')
                if type(ident) not in (int, str): return
                with self.lock:
                    active = self.active
                    if active is None or active[0] is not conn or ident != active[1]:
                        # Keep cancellation on the pending operation itself.
                        # Unknown and completed IDs consume no queue capacity.
                        if ident in state['queued']: state['queued'][ident] = True
                        return
                self.send(dict(request, params=dict(params, requestId=active[2])))
            return
        if method == 'initialize':
            if not isinstance(params, dict) or not isinstance(params.get('protocolVersion'), str):
                self.error(conn, request['id'], 'initialize requires a protocol version', -32602)
                return
            # A reconnect does not have to queue behind a long render.
            if self.cached_initialize(conn, request): return
        elif not state['initialized']:
            self.error(conn, request['id'], 'initialize this client before calling the server')
            return
        with self.lock:
            if conn not in self.clients: return
            ident = request['id']
            duplicate = (ident in state['queued'] or
                         (self.active is not None and self.active[0] is conn and self.active[1] == ident))
            if not duplicate:
                try:
                    self.requests.put_nowait((conn, request))
                    if method != 'initialize': state['queued'][ident] = False
                    state['pending'] += 1
                    state['drained'].clear()
                    return
                except queue.Full: pass
        if duplicate:
            self.error(conn, ident, 'request ID already pending; the original request may still run', -32600)
        else:
            self.error(conn, ident, 'bridge queue full; request was not sent')

    def client(self, conn, state):
        buffer = bytearray()
        try:
            while not self.stopped.is_set():
                timeout = FRAME_TIMEOUT if buffer else None
                if not select.select([conn], [], [], timeout)[0]:
                    # Don't discard previously accepted work just because
                    # this client's next frame has stalled.
                    with self.lock:
                        if state['pending']: continue
                    break
                # Admission cannot evict this peer between reading bytes and
                # accounting for them. Keep partial frames busy until complete.
                with self.lock:
                    if conn not in self.clients: break
                    try: chunk = conn.recv(65536, socket.MSG_DONTWAIT)
                    except BlockingIOError: continue
                    if not chunk:
                        state['eof'] = True
                        break
                    state['reading'] = True
                buffer.extend(chunk)
                while (end := buffer.find(b'\n')) != -1:
                    if end >= MAX_LINE: return
                    self.receive(conn, state, buffer[:end])
                    del buffer[:end+1]
                if len(buffer) >= MAX_LINE: return
                with self.lock:
                    state['reading'] = bool(buffer)
                    state['idle_since'] = time.monotonic()
            # An EOF with only queued actions releases its slot immediately.
            # Drain a pending initialization or an already-started response.
            with self.lock:
                # Pending also counts the handshake and a response still
                # being emitted after its upstream ID has been retired.
                drain = state['eof'] and state['pending'] > len(state['queued'])
            if drain: state['drained'].wait(DRAIN_TIMEOUT)
        except (OSError, ValueError): pass
        finally: self.drop(conn)

    def refuse_capacity(self, conn, read_request):
        # Bound handshake readers separately so stalled excess clients cannot
        # block accept() or create arbitrarily many threads.
        ident = None
        try:
            conn.settimeout(1)
            if read_request:
                with conn.makefile('rb') as stream:
                    line = stream.readline(MAX_LINE+1)
                if len(line) <= MAX_LINE:
                    request = json.loads(line)
                    if isinstance(request, dict) and type(request.get('id')) in (str, int):
                        ident = request['id']
        except (OSError, ValueError, RecursionError): pass
        try:
            error = dict(jsonrpc='2.0', id=ident, error=dict(code=-32001, message=CAPACITY_MESSAGE))
            conn.sendall((json.dumps(error)+'\n').encode())
        except OSError: pass
        finally:
            conn.close()
            if read_request: self.refusals.release()

    def accept(self, conn):
        victim = None
        with self.lock:
            if len(self.clients) >= MAX_CLIENTS:
                cutoff = time.monotonic() - IDLE_RECLAIM_SECONDS
                idle = [peer for peer, state in self.clients.items()
                        if not state['pending'] and not state['reading'] and not state['write_lock'].locked()
                        and state['idle_since'] <= cutoff and not select.select([peer], [], [], 0)[0]]
                if idle:
                    victim = min(idle, key=lambda peer: self.clients[peer]['idle_since'])
                    del self.clients[victim]
            admitted = len(self.clients) < MAX_CLIENTS
            if admitted:
                state = dict(initialized=False, write_lock=threading.Lock(), queued={},
                             idle_since=time.monotonic(), reading=False, pending=0,
                             drained=threading.Event(), eof=False)
                self.clients[conn] = state
        if victim is not None: self.drop(victim)
        if admitted:
            threading.Thread(target=self.client, args=(conn, state), daemon=True).start()
        elif self.refusals.acquire(blocking=False):
            threading.Thread(target=self.refuse_capacity, args=(conn, True), daemon=True).start()
        else:
            self.refuse_capacity(conn, False)

    def close(self):
        self.stopped.set()
        with self.lock: peers = list(self.clients)
        for peer in peers: self.drop(peer)


def main():
    root = Path(os.environ.get('LOGIC_MCP_BRIDGE_DIR', str(Path.home()/'Library/Application Support/Logic MCP Bridge')))
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    if root.is_symlink() or root.stat().st_uid != os.getuid() or root.stat().st_mode & 0o077:
        raise SystemExit('bridge directory must be owned by user and inaccessible to others')
    with (root / 'bridge.lock').open('a+') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise SystemExit('another bridge already owns this directory')
        serve_locked(root)


def serve_locked(root):
    path = root / 'bridge.sock'
    pid_path = root / 'bridge.pid'
    if path.exists() or path.is_symlink():
        info = path.lstat()
        if not stat.S_ISSOCK(info.st_mode) or info.st_uid != os.getuid():
            raise SystemExit('refusing to replace non-owned socket path')
        path.unlink()
    pid_path.unlink(missing_ok=True)
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as server:
        old = os.umask(0o177)
        try:
            server.bind(str(path))
        finally:
            os.umask(old)
        process = None
        broker = None
        try:
            os.chmod(path, 0o600)
            server.listen(MAX_CLIENTS)
            server.settimeout(.25)
            executable = Path(os.environ.get(
                'LOGIC_MCP_EXECUTABLE', str(Path.home() / 'Projects/logic-pro-mcp/local-bin/LogicProMCP')))
            process = subprocess.Popen(
                [str(executable)], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                stderr=sys.stderr, bufsize=0, env=dict(os.environ, LOGIC_PRO_BUNDLE_ID='com.apple.logic10'))
            broker = Broker(process)
            signal.signal(signal.SIGTERM, lambda *_: broker.stopped.set())
            signal.signal(signal.SIGINT, lambda *_: broker.stopped.set())
            with tempfile.NamedTemporaryFile(mode='w', dir=root, prefix='bridge-pid-', delete=False) as receipt:
                temporary_path = Path(receipt.name)
                receipt.write(f'{os.getpid()}\n')
            try:
                temporary_path.replace(pid_path)
            finally:
                temporary_path.unlink(missing_ok=True)
            print('shared bridge ready', flush=True)
            while not broker.stopped.is_set():
                try:
                    connection, _ = server.accept()
                except socket.timeout:
                    continue
                broker.accept(connection)
        finally:
            if broker is not None:
                broker.close()
            if process is not None:
                if process.poll() is None:
                    process.terminate()
                try:
                    process.wait(5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()
            pid_path.unlink(missing_ok=True)
            path.unlink(missing_ok=True)


if __name__ == '__main__': main()
