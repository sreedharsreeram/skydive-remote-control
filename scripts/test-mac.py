"""Loopback integration test. Demo mode never controls apps or captures a display."""
import http.client
import json
import pathlib
import subprocess
import os
import select

root = pathlib.Path(__file__).resolve().parents[1]
executable = root / "Mac/.build" / os.getenv("CONFIG", "debug") / "Remote"
server = subprocess.Popen([executable, "--demo"], stdout=subprocess.PIPE, text=True)
try:
    assert select.select([server.stdout], [], [], 10)[0], "server startup timed out"
    port, token = server.stdout.readline().strip().split()

    def call(path, expected=200, body=None, key=token, method=None):
        conn = http.client.HTTPConnection("127.0.0.1", int(port), timeout=4)
        headers = {"Authorization": "Bearer " + key} if key else {}
        conn.request(method or ("GET" if body is None else "POST"), path, body, headers)
        reply = conn.getresponse()
        data = reply.read()
        assert reply.status == expected, (reply.status, data[:80])
        assert reply.getheader("Cache-Control") == "no-store"
        conn.close()
        return data

    for path in ("/command", "/frame", "/status", "/stop", "/voice-ticket", "/voice-standby", "/voice"):
        call(path, 401, key="")
        call(path, 401, key="wrong", body="{}")
    call("/command", 404)
    call("/frame", 404, body="{}")
    call("/bogus", 404)
    call("/command", 413, "x" * 9000)
    for body in ("{", "{}", '{"instruction":44}'):
        call("/command", 400, body)
    for instruction in (" ", "abc\ndef", "abc\x00", "a" * 1001, "💡" * 501):
        call("/command", 400, json.dumps(dict(instruction=instruction)))
    assert b"ready" in call("/status")
    assert b"received" in call("/command", body=json.dumps(dict(instruction="Open Notes 📓")))
    assert b"received" in call("/status")
    assert call("/frame").startswith(b"\xff\xd8")
    assert b"stopped" in call("/stop", body="{}")
    assert b"ready" in call("/status")
    print("Loopback auth, routing, validation, demo state and JPEG checks passed.")
finally:
    server.terminate()
    server.wait(timeout=5)
