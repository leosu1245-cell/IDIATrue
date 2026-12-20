#!/usr/bin/env python3
"""Offline command contracts for Cursor and Claude Code. No clients or user configuration needed."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
from uuid import uuid4


CURSOR, CLAUDE = "--cursor", "--claude-code"
EMAIL, CUSTOM = "example.user@example.org", "private-fixture-saffron"
MATCH = "IORA blocked sensitive input. Review and redact it locally before retrying."
FAIL = "IORA could not complete the local privacy check. The request was blocked."
HIDE = {"hookSpecificOutput": {"hookEventName": "UserPromptSubmit", "suppressOriginalPrompt": True}}


def run(binary, home):
    env = {"HOME": str(home), "CFFIXED_USER_HOME": str(home), "TMPDIR": str(home), "PATH": "/usr/bin:/bin"}
    folder = home / "Library/Application Support/IDIA by IORA"
    folder.mkdir(parents=True, mode=0o700)
    rules, policy, audit = (folder / name for name in ("groups.json", "agent-guard.json", "gateway.jsonl"))
    cases = 0

    def put(path, value):
        path.write_text(json.dumps(value), encoding="utf-8")
        path.chmod(0o600)

    def prompt(mode, text="Summarize this paragraph.", attachments=None):
        event = "beforeSubmitPrompt" if mode == CURSOR else "UserPromptSubmit"
        message = {"hook_event_name": event, "prompt": text, "transcript_path": EMAIL, "session_id": CUSTOM}
        if attachments is not None:
            message["attachments"] = attachments
        return message

    def tool(arguments):
        return {"hook_event_name": "PreToolUse", "tool_name": "private_tool_name",
                "tool_input": arguments, "tool_use_id": CUSTOM}

    def check(mode, payload, reason=None, count=1):
        nonlocal cases
        cases += 1
        args = [mode] if isinstance(mode, str) else mode
        raw = payload if isinstance(payload, bytes) else json.dumps(payload).encode()
        old = audit.read_bytes() if audit.exists() else b""
        result = subprocess.run([str(binary), *args], input=raw, capture_output=True, env=env,
                                cwd=home, timeout=13, check=False)
        event = payload.get("hook_event_name") if isinstance(payload, dict) else None
        if mode == CURSOR:
            response = {"continue": False, "user_message": reason} if reason else {"continue": True}
            assert (result.returncode, json.loads(result.stdout), result.stderr) == (0, response, b""), cases
        elif reason:
            assert (result.returncode, result.stderr) == (2, (reason + "\n").encode()), cases
            # Oversize stdin is rejected before the event type is decoded.
            if mode == CLAUDE and event == "UserPromptSubmit" and len(raw) <= 4 * 1024 * 1024:
                assert json.loads(result.stdout) == HIDE, cases
            else:
                assert not result.stdout, cases
        else:
            assert (result.returncode, result.stdout.strip(), result.stderr) == (0, b"{}", b""), cases
        new = audit.read_bytes() if audit.exists() else b""
        if reason != MATCH:
            assert old == new, cases
            return
        assert new.startswith(old) and new[len(old):].count(b"\n") == 1, cases
        row = json.loads(new[len(old):])
        client = "Cursor" if mode == CURSOR else "Claude Code"
        label = "Tool" if event == "PreToolUse" else "Prompt"
        assert row.pop("timestamp") and row == {
            "method": client, "tool": f"{client} · {label}", "decision": "deny",
            "direction": "request", "count": count}, cases

    # Verify the isolated directory is in use before sending any matched data.
    put(policy, {"action": "block", "showOnMatch": False})
    rules.write_text("{")
    for mode in (CURSOR, CLAUDE):
        check(mode, prompt(mode), FAIL)
    put(rules, [{"id": str(uuid4()), "name": "offline", "enabled": True, "terms": [CUSTOM]}])
    for mode in (CURSOR, CLAUDE):
        check(mode, prompt(mode))
        check(mode, prompt(mode, attachments=[]))
        for bad in (b"invalid", {}, prompt(mode, None), prompt(mode, attachments="invalid"),
                    prompt(mode, attachments=[{"type": "unknown"}]), prompt(mode, "x" * (4 * 1024 * 1024))):
            check(mode, bad, FAIL)
    check(CLAUDE, tool({"command": "printf ok"}))
    check(CLAUDE, tool(None), FAIL)
    check(CLAUDE, tool(["not", "an", "object"]), FAIL)
    check(CLAUDE, prompt(CURSOR), FAIL)
    check(CURSOR, prompt(CLAUDE), FAIL)
    check(CURSOR, {"hook_event_name": "preToolUse", "tool_input": {"command": "pwd"}}, FAIL)
    check([CURSOR, CLAUDE], prompt(CURSOR), FAIL)
    check(["--unknown"], prompt(CLAUDE), FAIL)
    assert not audit.exists()

    for action in ("redact", "ask", "block"):
        put(policy, {"action": action, "showOnMatch": False})
        check(CURSOR, prompt(CURSOR, EMAIL), MATCH)
        check(CLAUDE, prompt(CLAUDE, CUSTOM), MATCH)
        check(CLAUDE, tool({"params": {"headers": {"Authorization": "synthetic"}}}), MATCH)
    check(CLAUDE, tool({"parts": ["example.user@", "example.org"]}), MATCH)
    check(CLAUDE, prompt(CLAUDE, attachments=[{"type": "document", "media_type": "application/pdf"}]))
    for mode, kind in ((CURSOR, "file"), (CLAUDE, "image")):
        attachment = {"type": kind, "file_path": "/fixture/" + CUSTOM + ".txt"}
        check(mode, prompt(mode, EMAIL, [attachment]), MATCH, 2)
        # Attachment references are metadata, never an instruction to open a file.
        attachment["file_path"] = "/fixture/nonexistent.txt"
        check(mode, prompt(mode, attachments=[attachment]))
    put(policy, {"action": "invalid", "showOnMatch": False})
    for mode in (CURSOR, CLAUDE):
        check(mode, prompt(mode), FAIL)
    for marker in (EMAIL, CUSTOM, "private_tool_name", "synthetic", "/fixture/"):
        assert marker not in audit.read_text(), "Hook input leaked into audit"
    assert not (home / ".cursor").exists() and not (home / ".claude").exists()
    print(f"Cursor and Claude Code hooks passed {cases} isolated protocol checks.")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 Scripts/test-client-hook.py /path/to/idia-hook")
    with tempfile.TemporaryDirectory(prefix="idia-client-hooks-") as temp:
        run(Path(sys.argv[1]).resolve(strict=True), Path(temp).resolve())
