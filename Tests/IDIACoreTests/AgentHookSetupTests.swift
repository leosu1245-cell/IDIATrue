import Foundation
import XCTest
@testable import IDIACore

final class AgentHookSetupTests: XCTestCase {
    private let fm = FileManager.default

    private func scratchHome() throws -> URL {
        let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return root
    }

    private func refuse(_ host: AgentHookSetup, home: URL, env: [String: String] = [:],
                        status: AgentHookSetup.Status = .unavailable,
                        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(host.status(home: home, environment: env), status, file: file, line: line)
        XCTAssertThrowsError(try host.prepare(home: home, environment: env), file: file, line: line)
    }

    func testStatusNeverCreatesAndPreparationUsesExactHostSchema() throws {
        let home = try scratchHome()
        let command = "'/Applications/IORA.app/Contents/MacOS/idia-hook'"
        let cursor: [String: Any] = ["type": "command", "command": command + " --cursor", "timeout": 15, "failClosed": true]
        let claude: [String: Any] = ["type": "command", "command": command + " --claude-code", "timeout": 15, "onFailure": "block"]
        let group = [["hooks": [claude]]]
        let workBuddy: [String: Any] = [
            "command": "/Applications/IORA.app/Contents/MacOS/idia-mcp",
            "args": ["--audit", home.path + "/Library/Application Support/IDIA by IORA/gateway.jsonl"]
        ]
        let expected: [AgentHookSetup: (String, [String: Any])] = [
            .codex: (".codex/hooks.json", try XCTUnwrap(JSONSerialization.jsonObject(with: ProjectHook.configuration()) as? [String: Any])),
            .cursor: (".cursor/hooks.json", ["version": 1, "hooks": ["beforeSubmitPrompt": [cursor]]]),
            .claudeCode: (".claude/settings.json", ["hooks": ["UserPromptSubmit": group, "PreToolUse": group]]),
            .workBuddy: (".workbuddy/mcp.json", ["mcpServers": ["idia": workBuddy]])
        ]
        for host in AgentHookSetup.allCases {
            XCTAssertEqual(host.status(home: home, environment: [:]), .absent)
        }
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: home.path).isEmpty)
        for host in AgentHookSetup.allCases {
            let (path, object) = try XCTUnwrap(expected[host])
            XCTAssertEqual(host.relativePath(environment: [:]), path)
            let file = home.appendingPathComponent(path)
            try host.prepare(home: home, environment: [:])
            XCTAssertEqual(host.status(home: home, environment: [:]), .prepared)
            let bytes = try Data(contentsOf: file)
            XCTAssertEqual(try JSONSerialization.jsonObject(with: bytes) as? NSDictionary, object as NSDictionary)
            if host == .codex { XCTAssertEqual(bytes, try ProjectHook.configuration()) }
            let attributes = try fm.attributesOfItem(atPath: file.path)
            XCTAssertEqual(attributes[.posixPermissions] as? NSNumber, 0o600)
            let dir = file.deletingLastPathComponent()
            XCTAssertEqual(try fm.attributesOfItem(atPath: dir.path)[.posixPermissions] as? NSNumber, 0o700)
            try host.prepare(home: home, environment: [:])
            XCTAssertEqual(try fm.attributesOfItem(atPath: file.path)[.systemFileNumber] as? NSNumber, attributes[.systemFileNumber] as? NSNumber)
            XCTAssertEqual(try fm.contentsOfDirectory(atPath: dir.path), [file.lastPathComponent])
        }
        let logFolder = home.appendingPathComponent("Library/Application Support/IDIA by IORA")
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: logFolder.path), [])
        XCTAssertEqual(try fm.attributesOfItem(atPath: logFolder.path)[.posixPermissions] as? NSNumber, 0o700)
    }

    func testWorkBuddyNeverWritesThroughASymlinkToCreateAnAuditFolder() throws {
        let home = try scratchHome()
        let elsewhere = try scratchHome()
        try fm.createSymbolicLink(at: home.appendingPathComponent("Library"), withDestinationURL: elsewhere)
        XCTAssertThrowsError(try AgentHookSetup.workBuddy.prepare(home: home, environment: [:]))
        XCTAssertFalse(fm.fileExists(atPath: home.appendingPathComponent(".workbuddy/mcp.json").path))
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: elsewhere.path).isEmpty)
    }

    func testInstalledPathChangeRecognizesOldTemplatesWithoutReplacingThem() throws {
        let home = try scratchHome()
        for host in AgentHookSetup.allCases {
            try host.prepare(home: home, environment: [:])
            let file = home.appendingPathComponent(host.relativePath(environment: [:]))
            let current = try String(contentsOf: file, encoding: .utf8)
            XCTAssertTrue(current.contains("/Applications/IORA.app/Contents/MacOS/"))
            let old = current.replacingOccurrences(of: "/Applications/IORA.app/", with: "/Applications/IDIA by IORA.app/")
            let original = Data(old.utf8)
            try original.write(to: file)
            refuse(host, home: home, status: .legacy)
            XCTAssertEqual(try Data(contentsOf: file), original)

            let custom = original + Data([10])
            try custom.write(to: file)
            refuse(host, home: home, status: .existing)
            XCTAssertEqual(try Data(contentsOf: file), custom)
        }
    }

    func testDifferentSettingsAreNeverMergedOrReplaced() throws {
        let home = try scratchHome()
        for host in AgentHookSetup.allCases {
            let file = home.appendingPathComponent(host.relativePath(environment: [:]))
            try host.prepare(home: home, environment: [:])
            let exact = try Data(contentsOf: file)
            var changed = exact
            changed[0] = 32
            for other in [Data(), Data(#"{"custom":"keep me"}"#.utf8), exact + Data([10]), changed] {
                try other.write(to: file)
                refuse(host, home: home, status: .existing)
                XCTAssertEqual(try Data(contentsOf: file), other)
                XCTAssertEqual(try fm.contentsOfDirectory(atPath: file.deletingLastPathComponent().path), [file.lastPathComponent])
            }
        }
    }

    func testOnlyUnambiguousAbsoluteCodexOverrideIsUsed() throws {
        let home = try scratchHome()
        let other = try scratchHome()
        let destination = other.appendingPathComponent("Codex Space", isDirectory: true)
        let env = ["CODEX_HOME": destination.path + "/"]
        let host = AgentHookSetup.codex
        let file = destination.appendingPathComponent("hooks.json")
        XCTAssertEqual(host.relativePath(environment: env), file.path)
        XCTAssertEqual(host.status(home: home, environment: env), .absent)
        XCTAssertFalse(fm.fileExists(atPath: destination.path))
        try host.prepare(home: home, environment: env)
        XCTAssertEqual(try Data(contentsOf: file), try ProjectHook.configuration())
        XCTAssertEqual(host.status(home: home, environment: env), .prepared)
        for path in ["", ".", "/", "relative", "~/custom", "//server/share", home.path + "/../other", home.path + "/test\0bad"] {
            refuse(host, home: home, env: ["CODEX_HOME": path])
        }
        refuse(.cursor, home: home, env: ["CURSOR_CONFIG_DIR": other.path])
        refuse(.claudeCode, home: home, env: ["CLAUDE_CONFIG_DIR": other.path])
        refuse(.workBuddy, home: home, env: ["WORKBUDDY_HOME": other.path])
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: home.path).isEmpty)
    }

    func testSymlinksHardLinksAndUnsafePermissionsAreUnavailable() throws {
        let home = try scratchHome()
        let other = try scratchHome()
        let link = home.appendingPathComponent(".cursor")
        try fm.createSymbolicLink(at: link, withDestinationURL: other)
        refuse(.cursor, home: home)
        refuse(.codex, home: home, env: ["CODEX_HOME": link.appendingPathComponent("subdir").path])
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: other.path).isEmpty)

        let dir = home.appendingPathComponent(".codex")
        let target = dir.appendingPathComponent("hooks.json")
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        let original = other.appendingPathComponent("global.json")
        let bytes = try ProjectHook.configuration()
        try bytes.write(to: original)
        try fm.createSymbolicLink(at: target, withDestinationURL: original)
        refuse(.codex, home: home)
        try fm.removeItem(at: target)
        try fm.linkItem(at: original, to: target)
        refuse(.codex, home: home)
        XCTAssertEqual(try Data(contentsOf: original), bytes)
        try fm.removeItem(at: target)
        try fm.setAttributes([.posixPermissions: 0o777], ofItemAtPath: dir.path)
        refuse(.codex, home: home)
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: dir.path).isEmpty)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        try bytes.write(to: target)
        try fm.setAttributes([.posixPermissions: 0o666], ofItemAtPath: target.path)
        refuse(.codex, home: home)
        XCTAssertEqual(try Data(contentsOf: target), bytes)
    }

    func testConcurrentPreparationLeavesOneCompleteFile() async throws {
        let home = try scratchHome()
        let host = AgentHookSetup.codex
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<12 {
                group.addTask { try? host.prepare(home: home, environment: [:]) }
            }
        }
        XCTAssertEqual(host.status(home: home, environment: [:]), .prepared)
        let directory = home.appendingPathComponent(".codex")
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: directory.path), ["hooks.json"])
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent("hooks.json")), try ProjectHook.configuration())
    }
}
