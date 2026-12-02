#!/usr/bin/env python3
"""Loopback-only native photo picker for iOS Simulator development."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlparse, parse_qs
import argparse
from collections import deque
import atexit
import json
import plistlib
import signal
import subprocess
import tempfile
import threading
import uuid

source = Path(__file__).with_name('MacPhotoPicker.swift')
bundle = Path(tempfile.gettempdir()) / 'HomeViewPhotoPicker.app'
executable = bundle / 'Contents/MacOS/HomeViewPhotoPicker'
executable.parent.mkdir(parents=True, exist_ok=True)
if not executable.exists() or executable.stat().st_mtime < source.stat().st_mtime:
    subprocess.run(['xcrun', 'swiftc', str(source), '-o', str(executable)], check=True)
info = {'CFBundleExecutable': 'HomeViewPhotoPicker', 'CFBundleIdentifier': 'com.jaimin.homeview.photo-picker', 'CFBundleName': 'HomeView Photo Picker', 'CFBundlePackageType': 'APPL', 'NSHighResolutionCapable': True}
(bundle / 'Contents/Info.plist').write_bytes(plistlib.dumps(info))

class PickerCoordinator:
    def __init__(self):
        self.lock = threading.Lock()
        self.active = None
        self.cancelled = deque(maxlen=128)
    @staticmethod
    def stop(process):
        if process.poll() is None:
            process.terminate()
            try: process.wait(timeout=2)
            except subprocess.TimeoutExpired:
                process.kill(); process.wait()
    def start(self, request_id, output):
        with self.lock:
            if request_id in self.cancelled: return None
            if self.active:
                self.stop(self.active[1])
            process = subprocess.Popen([str(executable), str(output)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            self.active = (request_id, process)
            return process
    def cancel(self, request_id=None):
        with self.lock:
            if request_id is not None: self.cancelled.append(request_id)
            if self.active and (request_id is None or request_id == self.active[0]):
                self.stop(self.active[1]); self.active = None
    def complete(self, request_id, process):
        with self.lock:
            if self.active == (request_id, process): self.active = None
    def status(self):
        with self.lock:
            return self.active[0] if self.active and self.active[1].poll() is None else None

coordinator = PickerCoordinator()
atexit.register(coordinator.cancel)
class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_): pass
    def reply(self, code, data=b'', content_type='application/octet-stream'):
        self.send_response(code)
        self.send_header('Content-Type', content_type)
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        if data: self.wfile.write(data)
    def do_GET(self):
        url = urlparse(self.path)
        if url.path == '/health':
            self.reply(200, json.dumps({'ready': True, 'active': coordinator.status()}).encode(), 'application/json'); return
        if self.headers.get('X-HomeView-Simulator') != 'homeview-companion' or self.headers.get('Origin'):
            self.reply(403); return
        request_id = parse_qs(url.query).get('id', [str(uuid.uuid4())])[0]
        if url.path == '/cancel':
            coordinator.cancel(request_id); self.reply(204); return
        if url.path != '/pick': self.reply(404); return
        with tempfile.NamedTemporaryFile(suffix='.image', delete=False) as output:
            output_path = Path(output.name)
        process = None
        try:
            process = coordinator.start(request_id, output_path)
            if process is None: self.reply(204); return
            try: process.wait(timeout=600)
            except subprocess.TimeoutExpired:
                coordinator.cancel(request_id); self.reply(204); return
            data = output_path.read_bytes()
            if not data: self.reply(204); return
            if len(data) > 75_000_000: self.reply(413); return
            self.reply(200, data)
            subprocess.run(['osascript', '-e', 'tell application "System Events" to tell process "DeviceHub" to set frontmost to true'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except (BrokenPipeError, ConnectionResetError):
            pass
        except OSError:
            try: self.reply(502)
            except OSError: pass
        finally:
            if process: coordinator.complete(request_id, process)
            output_path.unlink(missing_ok=True)

if __name__ == '__main__':
    parser = argparse.ArgumentParser(); parser.add_argument('--port', type=int, default=49731)
    args = parser.parse_args()
    server = ThreadingHTTPServer(('127.0.0.1', args.port), Handler)
    def shutdown_signal(*_): raise KeyboardInterrupt()
    signal.signal(signal.SIGTERM, shutdown_signal)
    print('HomeView Mac photo picker ready on 127.0.0.1:' + str(args.port), flush=True)
    try: server.serve_forever()
    except KeyboardInterrupt: pass
    finally: coordinator.cancel(); server.server_close()
