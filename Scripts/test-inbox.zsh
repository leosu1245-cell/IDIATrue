#!/bin/zsh
# Integration test for the live folder monitor. Refuse a non-isolated home.
set -euo pipefail
cd "$(dirname "$0")/.."
bin="$PWD/.build/release"
test -f "$bin/libIDIAFiles.a" || { echo "Run swift build -c release first." >&2; exit 1; }
stage="$(mktemp -d /private/tmp/IDIA-folder-test.XXXXXXXX)"
trap 'rm -rf "$stage"' EXIT
mkdir -m 700 "$stage/home"
cat > "$stage/WatchTest.swift" <<'SWIFT'
import Foundation
import IDIACore
import IDIAFiles
func L(_ zh: String, _ en: String) -> String { en }

@main struct WatchTest {
    @MainActor static func main() async throws {
        let root = ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"]!
        let fm = FileManager.default
        // cfprefsd can cache the "monitor" domain across temporary HOME values.
        let suite = "cc.idia.iora.inbox-test." + UUID().uuidString
        let settings = UserDefaults(suiteName: suite)!
        defer { settings.removePersistentDomain(forName: suite) }
        let expected = URL(fileURLWithPath: root).resolvingSymlinksInPath()
        guard root.hasPrefix("/private/tmp/IDIA-folder-test."), fm.homeDirectoryForCurrentUser.resolvingSymlinksInPath().path == expected.path,
            RuleStore.folder.resolvingSymlinksInPath().path.hasPrefix(expected.path + "/"), settings.string(forKey: "guardFolderKey") == nil
        else { print("Refusing non-isolated test"); exit(2) }
        try GuardSettings(action:.redact, showOnMatch:true).save()
        let guardUI = AgentFolders(defaults: settings)
        guardUI.enable()
        precondition(guardUI.enabled)
        func submit(_ name: String) throws {
            try Data("Contact test@example.org. File 042.".utf8).write(to: guardUI.inbox.appendingPathComponent(name))
        }
        func files() throws -> [URL] { try fm.contentsOfDirectory(at:guardUI.output, includingPropertiesForKeys:nil) }
        try submit("one.txt")
        try await Task.sleep(for:.seconds(5))
        let copies = try files()
        precondition(copies.count == 1 && guardUI.attention == 1)
        let body = try String(contentsOf: copies[0], encoding: .utf8)
        precondition(body.contains("[EMAIL_") && !body.contains("example.org"))
        try GuardSettings(action:.ask, showOnMatch:false).save()
        try submit("two.txt")
        try await Task.sleep(for:.seconds(5))
        precondition(guardUI.pending.count == 1)
        await guardUI.decide(guardUI.pending[0], release:true)
        let approved = try files().count
        precondition(approved == 2 && guardUI.pending.isEmpty)
        try GuardSettings(action:.block, showOnMatch:true).save()
        try submit("three.txt")
        try await Task.sleep(for:.seconds(5))
        let blocked = try files().count
        precondition(blocked == 2 && guardUI.attention == 3)
        guardUI.pause()
        try GuardSettings(action:.redact, showOnMatch:true).save()
        let afterRestart = AgentFolders(defaults: settings)
        afterRestart.enable()
        try await Task.sleep(for:.seconds(5))
        let unchanged = try files().count
        precondition(unchanged == 2 && afterRestart.attention == 0)
        afterRestart.pause()
        let events = try String(contentsOf: RuleStore.folder.appendingPathComponent("gateway.jsonl"), encoding: .utf8)
        precondition(events.split(separator:"\n").count == 4 && !events.contains("example.org") && !events.contains("one.txt"))
        print("PASS · Inbox automatic sharing, approval, refusal, non-replay and private audit")
    }
}
SWIFT
xcrun swiftc -parse-as-library -I "$bin" -module-cache-path "$stage/cache" Sources/IDIA/AgentFolders.swift "$stage/WatchTest.swift" "$bin/libIDIAFiles.a" "$bin/libIDIACore.a" -lz -o "$stage/monitor"
HOME="$stage/home" CFFIXED_USER_HOME="$stage/home" "$stage/monitor"
