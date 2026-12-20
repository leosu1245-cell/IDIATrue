#!/usr/bin/env python3
"""Offline contract tests for idia-hook. No Codex setup or real user data needed."""
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
from uuid import uuid4


MATCH = b"IORA blocked sensitive input. Review and redact it locally before retrying.\n"
FAIL = b"IORA could not complete the local privacy check. The request was blocked.\n"
EMAIL = "alex@example.com"
CUSTOM = "Example-Restricted-Project"
INACTIVE = "Example-Disabled-Project"
PRIVATE_TOOL = "synthetic_identifier_do_not_record"
PROMPT = "UserPromptSubmit"
TOOL = "PreToolUse"


def run(binary, home):
    directory = home / "Library" / "Application Support" / "IDIA by IORA"
    directory.mkdir(parents=True, mode=0o700)
    settings = directory / "agent-guard.json"
    rules = directory / "groups.json"
    audit = directory / "gateway.jsonl"
    env = {"PATH": "/usr/bin:/bin", "HOME": str(home), "CFFIXED_USER_HOME": str(home),
           "TMPDIR": str(home), "LC_ALL": "C"}
    cases = 0

    def put(path, payload):
        path.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
        path.chmod(0o600)

    def event(kind, value):
        return {"hook_event_name": kind, "prompt" if kind == PROMPT else "tool_input": value,
                "tool_name": PRIVATE_TOOL, "cwd": "/tmp/" + EMAIL,
                "session_id": CUSTOM, "transcript_path": EMAIL}

    def invoke(payload, expected):
        raw = payload if isinstance(payload, bytes) else json.dumps(payload, ensure_ascii=False).encode()
        result = subprocess.run([str(binary)], input=raw, stdout=subprocess.PIPE,
                                stderr=subprocess.PIPE, env=env, cwd=home, timeout=10, check=False)
        # Fixed output only. Never echo the synthetic hook input in test diagnostics.
        if expected is None:
            assert (result.returncode, result.stdout.strip(), result.stderr) == (0, b"{}", b""), "Unexpected pass response"
        else:
            assert (result.returncode, result.stdout, result.stderr) == (2, b"", expected), "Unexpected block response"

    def records():
        if not audit.exists():
            return []
        return [json.loads(line) for line in audit.read_text().splitlines()]

    def check(payload, expected=None, count=None):
        nonlocal cases
        previous = len(records())
        invoke(payload, expected)
        cases += 1
        log = records()
        if expected != MATCH:
            assert len(log) == previous, "Clean, unsupported or malformed events must not be logged as hits"
            return
        assert len(log) == previous + 1
        row = log[-1]
        assert set(row) == {"timestamp", "method", "tool", "direction", "decision", "count"}
        assert row["method"] == "Codex" and row["decision"] == "deny" and row["direction"] == "request"
        label = "Codex · Prompt" if payload["hook_event_name"] == PROMPT else "Codex · Tool"
        assert row["tool"] == label
        assert isinstance(row["count"], int) and row["count"] > 0
        if count is not None:
            assert row["count"] == count
        assert datetime.fromisoformat(row["timestamp"].replace("Z", "+00:00")).tzinfo is not None

    def policy(action):
        put(settings, {"action": action, "showOnMatch": False})

    policy("redact")
    # First prove this process uses the disposable rules directory with a
    # malformed store and a benign input. Never enable the application opener.
    rules.write_text("{")
    check(event(PROMPT, "summarize"), FAIL)
    put(rules, [{"id": str(uuid4()), "name": "fixture", "enabled": flag, "terms": [term]}
                for flag, term in [(True, CUSTOM), (False, INACTIVE)]])
    check(event(PROMPT, "summarize") | {"tool_input": EMAIL})
    check(event(TOOL, {"path": "public/notes.md", "flags": [True, False, None], "limit": 25}) | {"prompt": EMAIL})
    check(event(TOOL, None))
    check(event(PROMPT, INACTIVE))
    check(event("PostToolUse", {"token": EMAIL}) | {"prompt": EMAIL})
    assert not audit.exists()
    for action in ("redact", "ask", "block"):
        policy(action)
        check(event(PROMPT, "请联系 " + EMAIL), MATCH, 1)
        check(event(TOOL, {"args": ["echo", CUSTOM.lower()]}), MATCH, 1)
    check(event(PROMPT, "Email " + EMAIL + " and 13800138000."), MATCH, 2)
    check(event(TOOL, {EMAIL: "value"}), MATCH, 1)
    check(event(TOOL, {"path": "/home/" + EMAIL + "/notes.md"}), MATCH, 1)
    check(event(TOOL, {"url": "https://example.org/mail/alex%2540example.com"}), MATCH, 1)
    check(event(TOOL, {"items": [{"nested": [{"text": EMAIL}]}]}), MATCH, 1)
    check(event(TOOL, {"a": [13800138000, 4111111111111111]}), MATCH, 2)
    check(event(TOOL, 4111111111111111), MATCH, 1)
    check(event(TOOL, {"parts": ["alex@", "example.com"]}), MATCH, 1)
    check(event(TOOL, {"data": r'{"nested":{"field":"alex\u0040example.com"}}'}), MATCH, 1)
    check(event(TOOL, {"headers.Authorization": "synthetic"}), MATCH, 1)
    check(event(TOOL, {"arguments": ["--api-key", "synthetic"]}), MATCH, 1)
    check(event(TOOL, {"command": "apply patch: password=synthetic"}), MATCH, 1)
    check(event(TOOL, {"command": "printf ok"}))
    check(event(PROMPT, "plain text"))
    for bad in (b"", b"not json", {}, {"hook_event_name": TOOL}, {"hook_event_name": PROMPT},
                event(PROMPT, ["not a string"]), event(TOOL, "a\0b"),
                event(PROMPT, "x" * (4 * 1024 * 1024))):
        check(bad, FAIL)
    deeply_nested = "end"
    for _ in range(35):
        deeply_nested = [deeply_nested]
    check(event(TOOL, deeply_nested), FAIL)
    for bad in ({"action": "allow", "showOnMatch": False}, {"action": "ask"},
                {"action": "block", "showOnMatch": "no"}):
        put(settings, bad)
        check(event(PROMPT, "ordinary"), FAIL)
        check(event("SessionStart", EMAIL))
    policy("block")
    assert stat.S_IMODE(audit.stat().st_mode) == 0o600
    prior = len(records())
    with ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(lambda _: invoke(event(TOOL, EMAIL), MATCH), range(12)))
    assert len(records()) == prior + 12
    original = audit.read_text()
    for fragment in (PRIVATE_TOOL, EMAIL, "13800138000", "4111111111111111", CUSTOM, "synthetic", "notes.md"):
        assert fragment.lower() not in original.lower(), "Content leaked into audit"
    saved = home / "original-audit"
    audit.rename(saved)
    audit.symlink_to(saved)
    invoke(event(PROMPT, EMAIL), FAIL)
    assert saved.read_text() == original
    audit.unlink()
    os.link(saved, audit)
    invoke(event(TOOL, EMAIL), FAIL)
    assert saved.read_text() == original
    audit.unlink()
    settings.unlink()
    check(event(PROMPT, EMAIL), MATCH, 1)
    print(f"Codex hook passed {cases} contract checks, 12 concurrent denials and 2 unsafe-audit checks.")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 Scripts/test-codex-hook.py /path/to/idia-hook")
    with tempfile.TemporaryDirectory(prefix="idia-hook-") as temp:
        run(Path(sys.argv[1]).resolve(strict=True), Path(temp).resolve())
