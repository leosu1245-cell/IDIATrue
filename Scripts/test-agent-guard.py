#!/usr/bin/env python3
"""Build an isolated, UI-free test entry point around the real gateway sources."""
import json
import os
from pathlib import Path
import select
import subprocess
import sys
import tempfile

PROJECT = Path(__file__).resolve().parent.parent
GATEWAY = PROJECT / "Sources" / "IDIAGateway"
MAIL = "sample@example.com"
OTHER = "reply@example.org"

# Never change the production executable or provide it a test-mode switch. This
# alternate main is compiled in a temporary directory and has no desktop callbacks.
HARNESS = r'''
import Foundation
import IDIACore
import Darwin
let home = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"]!)
let expected = home.appendingPathComponent("Library/Application Support/IDIA by IORA")
guard RuleStore.folder.resolvingSymlinksInPath().path == expected.resolvingSymlinksInPath().path else { exit(70) }
if CommandLine.arguments.dropFirst().first == "--check-storage" {
    let policy = RuleStore.folder.appendingPathComponent("agent-guard.json")
    let first = GuardSettings(action: .block, showOnMatch: true)
    let second = GuardSettings(action: .ask, showOnMatch: false)
    try first.save()
    guard try GuardSettings.load() == first else { exit(73) }
    let snapshot = try FileHandle(forReadingFrom: policy)
    try second.save()
    let old = try JSONDecoder().decode(GuardSettings.self, from: snapshot.readToEnd() ?? Data())
    guard old == first, try GuardSettings.load() == second else { exit(74) }
    exit(0)
}
func signalEvent(_ text: String) { FileHandle.standardError.write(Data((text + "\n").utf8)) }
let ui = GuardInteraction(confirm: { _, _, preview, count, response in
    let data = try! JSONSerialization.data(withJSONObject: preview)
    let rendered = String(decoding: data, as: UTF8.self)
    guard !rendered.contains("@example."), !rendered.contains("secret-test") else { exit(71) }
    signalEvent(response ? "ask-response-\(count)" : "ask-request-\(count)")
    return FileManager.default.fileExists(atPath: home.appendingPathComponent("approved").path)
}, show: { signalEvent("show") })
do { try Gateway(Policy(Array(CommandLine.arguments.dropFirst())), ui: ui).run() }
catch { exit(72) }
'''


def build(temp):
    core = temp
    compiler = ["xcrun", "swiftc", "-module-cache-path", str(temp / "cache")]
    subprocess.run([*compiler, "-emit-module", "-emit-library", "-static", "-module-name", "IDIACore",
                    "-emit-module-path", core / "IDIACore.swiftmodule",
                    *sorted((PROJECT / "Sources" / "IDIACore").glob("*.swift")), "-o", core / "libIDIACore.a"], check=True)
    (temp / "main.swift").write_text(HARNESS)
    sources = sorted(p for p in GATEWAY.glob("*.swift") if p.name != "main.swift")
    subprocess.run([*compiler, "-I", core, *sources, temp / "main.swift", core / "libIDIACore.a",
                    "-o", temp / "gateway-test"], check=True)


def mock(capture):
    for line in sys.stdin:
        req = json.loads(line)
        if "id" not in req:
            continue
        if req["method"] == "initialize":
            result = {"protocolVersion": "2025-11-25", "capabilities": {"tools": {}}}
        elif req["method"] == "tools/call":
            with open(capture, "a") as stream:
                stream.write(line)
            args = req["params"]["arguments"]
            if args.get("change"):
                # Simulate the user changing the local setting between the two legs.
                rules = Path(capture).parent / "Library/Application Support/IDIA by IORA/agent-guard.json"
                rules.write_text(json.dumps({"action": "block", "showOnMatch": True}))
            text = OTHER if args.get("private") else "clean"
            result = {"content": [{"type": "text", "text": text}]}
        else:
            raise ValueError("Unexpected downstream request")
        print(json.dumps({"jsonrpc": "2.0", "id": req["id"], "result": result}), flush=True)


class Client:
    def __init__(self, home, *args):
        self.proc = subprocess.Popen([home / "gateway-test", *args], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                     stderr=subprocess.PIPE, bufsize=0, env={**os.environ, "HOME": str(home), "CFFIXED_USER_HOME": str(home)})
        self.seq = 0
        self.rpc("initialize", {"protocolVersion": "2025-11-25", "clientInfo": {"name":"test","version":"1"}, "capabilities": {}})
        self.proc.stdin.write(b'{"jsonrpc":"2.0","method":"notifications/initialized"}\n')

    def rpc(self, method, params, deny=False):
        self.seq += 1
        self.proc.stdin.write(json.dumps({"jsonrpc": "2.0", "id": self.seq, "method": method, "params": params}).encode() + b"\n")
        assert select.select([self.proc.stdout], [], [], 8)[0], "Timeout"
        wire = self.proc.stdout.readline().decode()
        assert wire and all(t not in wire for t in (MAIL, OTHER, "secret-test"))
        frame = json.loads(wire)
        assert frame["id"] == self.seq and ("error" in frame) == deny
        return frame.get("result")

    def call(self, name, deny=False, **arguments):
        frame = self.rpc("tools/call", {"name": name, "arguments": arguments}, deny)
        return None if deny else frame["content"][0]["text"]

    def close(self):
        self.proc.stdin.close()
        assert self.proc.wait(timeout=8) == 0
        return self.proc.stderr.read().decode().splitlines()


def test(home):
    folder = home / "Library/Application Support/IDIA by IORA"
    # Resolve the private /var alias against an existing directory before the
    # Swift harness compares it with Foundation's application-support URL.
    folder.mkdir(parents=True, mode=0o700)
    rules = folder / "agent-guard.json"
    subprocess.run([home / "gateway-test", "--check-storage"], check=True,
                   env={**os.environ, "HOME": str(home), "CFFIXED_USER_HOME": str(home)})
    assert rules.stat().st_mode & 0o777 == 0o600 and not list(folder.glob(".guard-*.tmp"))
    rules.unlink()
    print("PASS  Shared settings, private permissions and atomic replacement")
    approval = home / "approved"
    log, wire = home / "audit.jsonl", home / "wire.jsonl"
    shared = home / "shared"
    shared.mkdir()
    (shared / "note.txt").write_text(OTHER)

    def save(action, show=True):
        rules.write_text(json.dumps({"action": action, "showOnMatch": show}))
        rules.chmod(0o600)

    def events():
        return [(d["direction"], d["decision"], d["count"]) for d in map(json.loads, log.read_text().splitlines())]

    local = Client(home, "--root", shared, "--audit", log)
    assert "[EMAIL_" in local.call("idia_redact", text=MAIL)  # No policy: no wake-up.
    save("block")
    assert local.call("idia_redact", text="clean") == "clean"
    local.call("idia_redact", text=MAIL, deny=True)
    assert events()[-1] == ("request", "deny", 1)
    local.call("idia_read_file", path="note.txt", deny=True)
    assert events()[-1] == ("response", "deny", 1)
    save("redact", False)
    assert "[EMAIL_" in local.call("idia_read_file", path="note.txt")
    save("ask")
    local.call("idia_read_file", path="note.txt", deny=True)
    assert events()[-2:] == [("response", "ask", 1), ("response", "deny", 1)]
    approval.touch()
    assert "[EMAIL_" in local.call("idia_redact", text=MAIL)
    assert events()[-2:] == [("request", "ask", 1), ("request", "sanitize", 1)]
    for broken in ["", "{", "{}", '{"action":"redact","showOnMatch":0}',
                   '{"action":"redact","action":"block","showOnMatch":false}',
                   '{"action":"bad","showOnMatch":false}']:
        rules.write_text(broken)
        local.call("idia_redact", text="clean", deny=True)
    rules.unlink()
    rules.symlink_to(home / "missing")
    local.call("idia_redact", text="clean", deny=True)
    rules.unlink()
    assert "[EMAIL_" in local.call("idia_redact", text=MAIL)
    assert local.close() == ["show", "show", "ask-response-1", "show", "ask-request-1", "show"]
    print("PASS  Live local policy, files, missing or invalid rules, no clean or disabled wake-ups")

    proxy = Client(home, "--allow", "echo", "--ask", "confirm", "--audit", log, "--",
                   sys.executable, str(Path(__file__).resolve()), "--mock", wire)
    save("block")
    proxy.call("echo", text=MAIL, deny=True)
    assert not wire.exists()
    save("redact")
    assert proxy.call("echo", text=MAIL, password="secret-test") == "clean"
    assert "[EMAIL_" in wire.read_text() and "[IDIA_SECRET]" in wire.read_text()
    assert events()[-2:] == [("request", "sanitize", 2), ("response", "allow", 0)]
    proxy.call("echo", change=True, private=True, deny=True)
    assert events()[-1] == ("response", "deny", 1)
    save("ask")
    assert "[EMAIL_" in proxy.call("confirm", text=MAIL, private=True)
    assert events()[-4:] == [("request", "ask", 1), ("request", "sanitize", 1),
                             ("response", "ask", 1), ("response", "sanitize", 1)]
    approval.unlink()
    sent = wire.read_text()
    proxy.call("confirm", text="clean", deny=True)
    proxy.call("echo", text=MAIL, deny=True)
    assert wire.read_text() == sent
    assert proxy.close() == ["show", "show", "show", "ask-request-1", "show",
                             "ask-response-1", "show", "ask-request-0", "ask-request-1", "show"]
    assert all(s not in log.read_text() + wire.read_text() for s in (MAIL, OTHER, "secret-test", str(home)))
    print("PASS  Real child process, request and result controls, no double approval, exact private audit counts")


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--mock":
        mock(sys.argv[2])
    else:
        with tempfile.TemporaryDirectory(prefix="IDIA-agent-guard-") as path:
            isolated = Path(path).resolve()
            build(isolated)
            test(isolated)
