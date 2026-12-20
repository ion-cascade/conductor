#!/usr/bin/env python3
"""Relay an SSH stdio stream to the owner-only Mac Unix socket."""
from collections import Counter
import json
import os
from pathlib import Path
import socket
import sys
import threading
import time

if __package__:
    from .logic_bridge_server import MAX_LINE, MAX_WIRE_LINE
else:
    from logic_bridge_server import MAX_LINE, MAX_WIRE_LINE


def connect(path):
    # Retry only before sending any MCP bytes. A failed connect may leave a
    # socket unusable, so every admission attempt owns a fresh descriptor.
    deadline = time.monotonic() + 8
    while time.monotonic() < deadline:
        conn = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        try:
            conn.settimeout(max(.01, deadline - time.monotonic()))
            conn.connect(str(path))
            conn.settimeout(None)
            return conn
        except (FileNotFoundError, ConnectionRefusedError, BlockingIOError, socket.timeout):
            conn.close()
            time.sleep(.1)
        except OSError:
            conn.close()
            raise
    raise SystemExit('Logic bridge unavailable after 8s. No request was sent. Check the Mac login launcher.')


def message_id(line):
    # Only track complete request/reply pairs. Forward the original bytes.
    try:
        message = json.loads(line)
        if isinstance(message, dict) and type(message.get('id')) in (int, str):
            return message['id']
    except (ValueError, RecursionError):
        pass
    return None


def relay(conn):
    input_ended = threading.Event()
    lock = threading.Lock()
    pending = Counter()

    def forward():
        buffer = bytearray()
        try:
            while True:
                chunk = os.read(0, 65536)
                if not chunk:
                    if not buffer: input_ended.set()
                    break
                # Forward fragments promptly so the broker can protect a
                # connection receiving an incomplete frame under pressure.
                buffer.extend(chunk)
                while (end := buffer.find(b'\n')) != -1:
                    ident = message_id(buffer[:end])
                    if ident is not None:
                        with lock: pending[ident] += 1
                    del buffer[:end+1]
                if len(buffer) >= MAX_LINE: break
                conn.sendall(chunk)
        except OSError:
            pass
        finally:
            try: conn.shutdown(socket.SHUT_WR)
            except OSError: pass

    threading.Thread(target=forward, daemon=True).start()
    try:
        with conn.makefile('rb') as replies:
            while True:
                line = replies.readline(MAX_WIRE_LINE + 1)
                if not line:
                    with lock:
                        if input_ended.is_set() and not pending: return
                    break
                if len(line) > MAX_WIRE_LINE or not line.endswith(b'\n'): break
                sys.stdout.buffer.write(line)
                sys.stdout.buffer.flush()
                ident = message_id(line)
                with lock:
                    if ident in pending:
                        pending[ident] -= 1
                        if not pending[ident]: del pending[ident]
    except OSError:
        pass
    # A dead socket is never proof that an attempted write failed. Keep
    # diagnostics off the JSON-RPC channel and leave reconnect to the client.
    raise SystemExit('Bridge connection closed. Reconnect and check the project before repeating a write.')


def main():
    root = Path(os.environ.get('LOGIC_MCP_BRIDGE_DIR', str(Path.home()/'Library/Application Support/Logic MCP Bridge')))
    with connect(root / 'bridge.sock') as conn:
        relay(conn)


if __name__ == '__main__':
    main()
