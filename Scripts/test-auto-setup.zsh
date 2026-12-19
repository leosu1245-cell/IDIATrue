#!/bin/zsh
# Validate the generated settings against real helpers, without launching
# clients, granting trust, or using the current user's home directory.
set -euo pipefail
cd "$(dirname "$0")/.."
stage="$(mktemp -d /private/tmp/IDIA-connections.XXXXXXXX)"
trap 'rm -rf "$stage"' EXIT
mkdir -m 700 "$stage/home"
bin="$PWD/.build/release"
if [[ -f "$bin/IDIACore.o" ]]; then
    swift_modules="$bin"; objects=("$bin/IDIACore.o")
else
    swift_modules="$bin/Modules"; objects=("$bin"/IDIACore.build/*.swift.o)
fi
cat > "$stage/setup.swift" <<'SWIFT'
import Foundation
import IDIACore
let expected = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
let home = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath()
guard CommandLine.arguments[1].hasPrefix("/private/tmp/IDIA-connections."), home.path == expected.path,
      RuleStore.folder.resolvingSymlinksInPath().path.hasPrefix(expected.path + "/"),
      try FileManager.default.contentsOfDirectory(atPath: home.path).isEmpty else { exit(70) }
for client in AgentHookSetup.allCases {
    guard client.status() == .absent else { exit(71) }
    try client.prepare()
    guard client.status() == .prepared else { exit(72) }
}
SWIFT
xcrun swiftc -I "$swift_modules" "$stage/setup.swift" "${objects[@]}" -o "$stage/setup"
/usr/bin/env -i PATH=/usr/bin:/bin HOME="$stage/home" CFFIXED_USER_HOME="$stage/home" "$stage/setup" "$stage/home"
python3 - "$stage/home" "${1:-$bin}" <<'PY'
import json, pathlib, shlex, subprocess, sys
home, binaries = map(pathlib.Path, sys.argv[1:])
env = {"PATH": "/usr/bin:/bin", "HOME": str(home), "CFFIXED_USER_HOME": str(home)}
def load(name):
    return json.loads((home / name).read_text())
def execute(name, args, frames):
    p = subprocess.run([binaries / name, *args], cwd=home, env=env,
                       input="".join(json.dumps(frame) + "\n" for frame in frames),
                       capture_output=True, text=True, timeout=15)
    assert not any(value in p.stdout + p.stderr for value in ["sample@example.org", "13800001234"])
    return p
sample = "联系 sample@example.org 和 13800001234"
expected = "/Applications/IDIA by IORA.app/Contents/MacOS/"
for file, event, args in [
        (".codex/hooks.json", "UserPromptSubmit", []),
        (".cursor/hooks.json", "beforeSubmitPrompt", ["--cursor"]),
        (".claude/settings.json", "UserPromptSubmit", ["--claude-code"])]:
    item = load(file)["hooks"][event][0]
    command = item["command"] if "command" in item else item["hooks"][0]["command"]
    assert shlex.split(command) == [expected + "idia-hook", *args]
    for prompt, sensitive in [("Rewrite this introduction",False),(sample,True)]:
        p = execute("idia-hook",args,[{"hook_event_name":event,"prompt":prompt}])
        if event == "beforeSubmitPrompt":
            assert p.returncode == 0 and json.loads(p.stdout)["continue"] == (not sensitive)
        else:
            assert p.returncode == (2 if sensitive else 0)
server = load(".workbuddy/mcp.json")["mcpServers"]["idia"]
assert server["command"] == expected + "idia-mcp"
assert len(server["args"]) == 2 and server["args"][0] == "--audit"
log = home / "Library/Application Support/IDIA by IORA/gateway.jsonl"
assert pathlib.Path(server["args"][1]).resolve() == log.resolve()
def call(n, method, params):
    frame = {"jsonrpc":"2.0","method":method,"params":params}
    if n is not None: frame["id"]=n
    return frame
p = execute("idia-mcp",server["args"],[
    call(1,"initialize",{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"fixture","version":"1"}}),
    call(None,"notifications/initialized",{}),call(2,"tools/list",{}),
    call(3,"tools/call",{"name":"idia_redact","arguments":{"text":sample}})])
frames = {row["id"]: row["result"] for row in map(json.loads,p.stdout.splitlines())}
assert [item["name"] for item in frames[2]["tools"]] == ["idia_redact"]
text = frames[3]["content"][0]["text"]
assert "[EMAIL_" in text and "[PHONE_" in text
assert all(value not in log.read_text() for value in ["sample@example.org","13800001234"])
print("PASS · Four fresh profiles, built-in rules, prompt denials, text-only WorkBuddy tool, redacted output and private audit")
PY
