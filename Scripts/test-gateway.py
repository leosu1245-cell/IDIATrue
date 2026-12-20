#!/usr/bin/env python3
"""Offline integration tests. Run with the absolute path to a built idia-mcp."""
import contextlib
import json
import os
from pathlib import Path
import select
import subprocess
import sys
import tempfile

LEGACY = "2025-11-25"
MODERN = "2026-07-28"
META = {"io.modelcontextprotocol/protocolVersion": MODERN,
        "io.modelcontextprotocol/clientCapabilities": {},
        "io.modelcontextprotocol/clientInfo": {"name": "alex@example.com", "version": "1"}}
EMAIL = "alex@example.com"
OTHER = "casey@example.org"
TERM = "MAGIC_WALL_2026"
KEY = "synthetic-private-value"
URL = "docs://public/notes"


def emit(payload):
    print(json.dumps({"jsonrpc": "2.0", **payload}), flush=True)


def mock_server(capture):
    """A real child process. Capture exactly what the proxy sends downstream."""
    for line in sys.stdin:
        frame = json.loads(line)
        with open(capture, "a", encoding="utf-8") as file:
            file.write(line)
        method = frame.get("method")
        if "id" not in frame or method is None:
            continue
        ident = frame["id"]
        params = frame.get("params", {})
        if method == "initialize":
            result = {"protocolVersion": LEGACY, "serverInfo": {"name": OTHER, "version": "1"},
                      "capabilities": {"tools": {}, "resources": {}, "prompts": {}, "logging": {}},
                      "instructions": "password=" + KEY}
        elif method == "server/discover":
            result = {"supportedVersions": [MODERN], "capabilities": {"tools": {}, "resources": {}}}
        elif method == "tools/list":
            result = {"tools": [{"name": name, "description": "Contact " + OTHER,
                                 "inputSchema": {"type": "object", "properties": {"password": {"type": "string"}}}}
                                for name in ("echo", "delete", "review", "unlisted")]}
        elif method == "resources/list":
            result = {"resources": [{"name": OTHER, "uri": u}
                                    for u in (URL, "docs://internal/note", "docs://public/../other")]}
        elif method == "resources/read":
            result = {"contents": [{"uri": params["uri"], "text": "Contact " + OTHER}]}
        elif method == "tools/call":
            case = params["arguments"].get("case")
            if case == "bad":
                emit({"id": ident, "error": {"code": -32602, "message": OTHER, "data": {"password": KEY}}})
                continue
            if case == "image":
                result = {"content": [{"type": "image", "data": "opaque", "mimeType": "image/png"}]}
            elif case == "split":
                result = {"content": [{"type": "text", "text": "casey@"}, {"type": "text", "text": "example.org"}]}
            elif case == "broken":
                print("MALFORMED " + OTHER, flush=True)
                continue
            elif case == "wait":
                continue
            else:
                emit({"method": "notifications/message", "params": {"data": "password=" + KEY}})
                emit({"id": "server-request", "method": "roots/list"})
                result = {"content": [{"type": "text", "text": "Contact " + OTHER + " " + TERM}],
                          "structuredContent": {"contact": OTHER, "tokens": [{"password": KEY}, {"ip": "192.168.10.12"}]},
                          "_meta": {"private": KEY}}
        else:
            raise AssertionError("Unexpected request at downstream")
        emit({"result": result, "id": ident})


class Client:
    def __init__(self, *args):
        self.proc = subprocess.Popen([binary, *map(str, args)], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                     stderr=subprocess.PIPE, bufsize=0, env={**os.environ, "IDIA_DUMMY": KEY})
        self.seq = 0

    def send(self, frame):
        self.proc.stdin.write(json.dumps({"jsonrpc": "2.0", **frame}).encode() + b"\n")

    def receive(self):
        assert select.select([self.proc.stdout], [], [], 10)[0], "gateway reply timed out"
        data = self.proc.stdout.readline()
        assert data, "gateway closed early"
        text = data.decode()
        for secret in (OTHER, KEY, TERM, "192.168.10.12"):
            assert secret not in text, "unprotected result"
        return json.loads(text)

    def request(self, method, params=None, modern=False, deny=False):
        self.seq += 1
        payload = dict(params or {})
        if modern:
            payload["_meta"] = META
        self.send({"id": self.seq, "method": method, "params": payload})
        response = self.receive()
        assert response["id"] == self.seq
        if deny:
            assert "error" in response, response
            return response["error"]
        assert "result" in response, response
        return response["result"]

    def hello(self):
        result = self.request("initialize", {"protocolVersion": LEGACY, "capabilities": {"roots": {}},
                                             "clientInfo": {"name": EMAIL, "version": "1"}})
        assert result["serverInfo"]["name"] == "IDIA" and result["serverInfo"]["title"] == "IORA"
        assert "prompts" not in result["capabilities"]
        self.send({"method": "notifications/initialized", "params": {"private": KEY}})

    def call(self, name, args, **opts):
        return self.request("tools/call", {"name": name, "arguments": args, "_meta": {"private": KEY}}, **opts)

    def close(self):
        try:
            self.proc.stdin.close()
            self.proc.wait(timeout=5)
            stderr = self.proc.stderr.read().decode()
            assert self.proc.returncode == 0, stderr
            assert all(s not in stderr for s in (EMAIL, OTHER, KEY, TERM))
        finally:
            if self.proc.poll() is None:
                self.proc.kill()
            self.proc.stdout.close()
            self.proc.stderr.close()


@contextlib.contextmanager
def session(*args):
    client = Client(*args)
    try:
        yield client
    finally:
        client.close()


def run(folder):
    capture = folder / "wire.jsonl"
    audit = folder / "private.jsonl"
    policy = folder / "policy.json"
    policy.write_text(json.dumps({"terms": [TERM], "allow": ["echo", "delete"], "ask": ["review"],
                                  "deny": ["delete"], "resourcePrefixes": ["docs://public/"]}))
    external = ["--policy", policy, "--audit", audit, "--", sys.executable, Path(__file__).resolve(), "--mock", capture]

    with session(*external[4:]) as c:
        c.hello()
        assert not c.request("tools/list")["tools"]
        c.call("echo", {"text": "blocked"}, deny=True)
        c.request("resources/list", deny=True)
    print("PASS  No external tools or resources available before an explicit grant")

    with session() as c:
        c.call("idia_redact", {"text": EMAIL}, deny=True)
        c.hello()
        assert [t["name"] for t in c.request("tools/list")["tools"]] == ["idia_redact"]
        redacted = c.call("idia_redact", {"text": "Contact " + EMAIL})["content"][0]["text"]
        assert EMAIL not in redacted and "[EMAIL_" in redacted
        nested_json = '{"x-api-key":"' + KEY + '","email":"alex\\u0040example.com"}'
        result = c.call("idia_redact", {"text": nested_json})["content"][0]["text"]
        assert "[IDIA_SECRET]" in result and "[EMAIL_" in result
        c.call("idia_read_file", {"path": "data.txt"}, deny=True)
        c.request("prompts/get", deny=True)
    print("PASS  Local initialize, built-in scrubber, default-deny filesystem and unsupported methods")

    root = folder / "authorized folder"
    nested = root / "sub"
    nested.mkdir(parents=True)
    (nested / "资料.txt").write_text("Synthetic sample " + EMAIL + "\npassword=" + KEY)
    (root / ".env").write_text(KEY)
    (root / "binary").write_bytes(b"\xff\x00" + KEY.encode())
    (root / "excess").write_bytes(b"x" * (1_048_576 + 1))
    outside = folder / "outside.txt"
    outside.write_text(KEY)
    (root / "symlink").symlink_to(outside)
    (root / "linked-dir").symlink_to(folder, target_is_directory=True)
    os.link(outside, root / "link")
    os.mkfifo(root / "pipe")
    with session("--root", root, "--audit", audit) as c:
        c.hello()
        text = c.call("idia_read_file", {"path": "sub/资料.txt"})["content"][0]["text"]
        assert "Synthetic sample" in text and EMAIL not in text and "[EMAIL_" in text
        for name in ("../outside.txt", "/etc/passwd", "sub/../../outside.txt", ".env", "binary", "excess", "symlink",
                     "linked-dir/outside.txt", "link", "pipe", "sub", "sub/资料.txt\x00", "", "sub//资料.txt"):
            c.call("idia_read_file", {"path": name}, deny=True)
    print("PASS  Scoped UTF-8 read and 14 denied path, link, binary, FIFO and size cases")

    with session("--allow", "idia_read_file", "--", binary, "--root", root) as c:
        c.hello()
        assert [t["name"] for t in c.request("tools/list")["tools"]] == ["idia_read_file"]
        result = c.call("idia_read_file", {"path": "sub/资料.txt"})["content"][0]["text"]
        assert EMAIL not in result and "[EMAIL_" in result
        c.call("idia_redact", {"text": EMAIL}, deny=True)
    print("PASS  Real IORA proxy to an independently launched, root-restricted local MCP server")

    with session(*external) as c:
        c.hello()
        tools = c.request("tools/list")["tools"]
        assert [tool["name"] for tool in tools] == ["echo", "review"]
        assert tools[0]["inputSchema"]["properties"]["password"]["type"] == "string"
        assert "[EMAIL_" in tools[0]["description"]
        c.call("unlisted", {"x": "blocked"}, deny=True)
        c.call("delete", {"x": "blocked"}, deny=True)
        c.call("review", {"oversize": "x" * 1300}, deny=True)
        c.call("echo", {"blob": "opaque"}, deny=True)
        c.call("echo", {"input": [{"type": "image", "data": "opaque"}]}, deny=True)
        c.call("echo", {"data": "opaque", "encoding": "base64"}, deny=True)
        c.call("echo", {EMAIL: "blocked"}, deny=True)
        c.request("resources/read", {"uri": "docs://private/data"}, deny=True)
        for uri in ("docs://public/../private", "docs://public/%2e%2e/private", "docs://public/a?q=x"):
            c.request("resources/read", {"uri": uri}, deny=True)
        resources = c.request("resources/list")["resources"]
        assert [e["uri"] for e in resources] == [URL]
        assert "[EMAIL_" in c.request("resources/read", {"uri": URL})["contents"][0]["text"]
        result = c.call("echo", {"notes": [{"contact": EMAIL, "api_key": KEY}, TERM, 13812345678]})
        assert "[EMAIL_" in result["content"][0]["text"] and "[CUSTOM_" in result["content"][0]["text"]
        assert result["structuredContent"]["tokens"][0]["password"] == "[IDIA_SECRET]"
        c.call("echo", {"case": "bad"}, deny=True)
        c.call("echo", {"case": "image"}, deny=True)
        c.call("echo", {"case": "split"}, deny=True)
        c.call("echo", {"chunks": ["alex@", "example.com"]}, deny=True)
        print("PASS  Sensitive data split across adjacent text parts is denied in both directions")
        c.send({"id": "cancelme", "method": "tools/call", "params": {"name": "echo", "arguments": {"case": "wait"}}})
        c.send({"method": "notifications/cancelled", "params": {"requestId": "cancelme", "reason": KEY}})
        c.request("tools/list")
    print("PASS  Real stdio subprocess, filtered discovery, caller policies, nested fields, resource scope, cancellation")

    captured = capture.read_text()
    forbidden = (KEY, EMAIL, OTHER, TERM, "13812345678", "blocked", "oversize", "unlisted", "private/data", "opaque")
    assert all(value not in captured for value in forbidden), "Downstream received unexpected source data"
    assert "[EMAIL_" in captured and "[CUSTOM_" in captured and "[PHONE_" in captured and "[IDIA_SECRET]" in captured
    assert "notifications/cancelled" in captured
    events = [json.loads(line) for line in audit.read_text().splitlines()]
    assert stat_private(audit) and all(set(event) == {"timestamp", "method", "tool", "count", "direction", "decision"} for event in events)
    assert all(value not in audit.read_text() for value in forbidden)
    assert {"allow", "deny", "ask", "sanitize", "error"} <= {e["decision"] for e in events}
    print("PASS  Wire has tokens only for known samples, metadata stripped, audit has counts and decisions only")

    for args in ([], external):
        with session(*args) as c:
            assert MODERN in c.request("server/discover", modern=True)["supportedVersions"]
            assert c.request("tools/list", modern=True)["resultType"] == "complete"
            result = c.call("echo" if args else "idia_redact", {"text": EMAIL}, modern=True)
            assert "[EMAIL_" in result["content"][0]["text"]
    print("PASS  Per-request metadata and discovery with local and external tools")

    bad = folder / "bad.json"
    bad.write_text('{"allowAll": ["*"]}')
    public = folder / "unsafe.log"
    public.touch(mode=0o644)
    public.chmod(0o644)
    for args in (["--policy", bad], ["--audit", public], ["--root", "/"], ["--root", root, *external],
                 ["--resource-prefix", "docs://public", "--", sys.executable], ["--allow", "*"]):
        result = subprocess.run([binary, *args], stdin=subprocess.DEVNULL, capture_output=True, timeout=5)
        assert result.returncode != 0 and not result.stdout and KEY.encode() not in result.stderr
    print("PASS  Invalid policy, unsafe audit permissions, broad root and ambiguous configuration fail closed")

    c = Client(*external)
    c.hello()
    c.send({"id": 987, "method": "tools/call", "params": {"name": "echo", "arguments": {"case": "broken"}}})
    c.proc.wait(timeout=5)
    assert c.proc.returncode != 0 and not c.proc.stdout.read() and OTHER.encode() not in c.proc.stderr.read()
    print("PASS  Malformed downstream traffic closes session without raw response or stderr")


def stat_private(file):
    return file.stat().st_mode & 0o077 == 0


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--mock":
        assert "IDIA_DUMMY" not in os.environ
        mock_server(sys.argv[2])
    else:
        binary = str(Path(sys.argv[1] if len(sys.argv) > 1 else ".build/debug/idia-mcp").resolve())
        with tempfile.TemporaryDirectory(prefix="idia-mcp-") as test_folder:
            run(Path(test_folder))
