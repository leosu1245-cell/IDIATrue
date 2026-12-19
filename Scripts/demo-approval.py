#!/usr/bin/env python3
"""Use the installed gateway and example configuration to prompt for a fictional file."""
import json, pathlib, subprocess, sys

root = pathlib.Path(__file__).resolve().parent.parent
settings = json.loads((root/"Examples"/"IDIA-demo.json").read_text())["mcpServers"]["idia"]
binary = "/Applications/IDIA by IORA.app/Contents/MacOS/idia-mcp"
assert settings["command"] == binary
assert settings["args"] == ["--root", str(root/"Examples"/"Shared"), "--allow", "idia_redact", "--ask", "idia_read_file"]
with subprocess.Popen([binary, *settings["args"]],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True) as proc:
    def send(frame):
        proc.stdin.write(json.dumps(dict(jsonrpc="2.0", **frame)) + "\n")
        proc.stdin.flush()
        if "id" in frame:
            return json.loads(proc.stdout.readline())
    assert "result" in send({"id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","clientInfo":{"name":"IDIA demo","version":"1"},"capabilities":{}}})
    send({"method":"notifications/initialized"})
    response = send({"id":2,"method":"tools/call","params":{"name":"idia_read_file","arguments":{"path":"brief.txt"}}})
    if "error" in response:
        assert response["error"]["code"] == -33001
        print("DENY · no file content returned")
    else:
        text = response["result"]["content"][0]["text"]
        assert all(value not in text for value in ["alex@example.com","555-0147","demo-only-fictional-000"])
        assert all(marker in text for marker in ["[EMAIL_", "[PHONE_", "[SECRET_"])
        print("SANITIZE · email, phone and key replaced before delivery")
    proc.stdin.close()
