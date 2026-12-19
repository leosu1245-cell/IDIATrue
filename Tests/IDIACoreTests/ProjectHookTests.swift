import XCTest
@testable import IDIACore

final class ProjectHookTests: XCTestCase {
    private func scratchDirectory() throws -> URL {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        addTeardownBlock { try fm.removeItem(at: root) }
        return root
    }

    private func assertGlobal(_ project: URL, home: URL, environment: [String: String] = [:],
                              file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try ProjectHook.install(in: project, home: home, environment: environment),
                             file: file, line: line) { error in
            XCTAssertEqual(error as? ProjectHook.Failure, .globalScope, file: file, line: line)
        }
    }

    func testHomeAndDefaultConfigurationAreNotProjects() throws {
        let fm = FileManager.default
        let home = try scratchDirectory()
        let alternate = try scratchDirectory()
        let config = home.appendingPathComponent(".codex")
        assertGlobal(home, home: home)
        assertGlobal(alternate, home: home, environment: ["HOME": alternate.path])
        XCTAssertFalse(fm.fileExists(atPath: config.path))
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: alternate.path).isEmpty)
        try fm.createDirectory(at: config, withIntermediateDirectories: false)
        assertGlobal(config, home: home, environment: ["CODEX_HOME": alternate.path])
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: config.path).isEmpty)
    }

    func testCustomConfigurationIsProtectedBeforeCreation() throws {
        let home = try scratchDirectory()
        let project = home.appendingPathComponent("work")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: false)
        for path in [project.appendingPathComponent(".codex").path, "~/work/.codex"] {
            assertGlobal(project, home: home, environment: ["CODEX_HOME": path])
        }
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: project.path).isEmpty)
        // A sibling configuration does not prevent normal project installation.
        try ProjectHook.install(in: project, home: home, environment: ["CODEX_HOME": home.appendingPathComponent("other").path])
        XCTAssertTrue(FileManager.default.fileExists(atPath: project.appendingPathComponent(".codex/hooks.json").path))
    }

    func testGlobalAliasesAreComparedByDirectoryIdentity() throws {
        let fm = FileManager.default
        let home = try scratchDirectory()
        let project = try scratchDirectory()
        let config = project.appendingPathComponent(".codex")
        try fm.createDirectory(at: config, withIntermediateDirectories: false)
        let alias = home.appendingPathComponent("custom")
        try fm.createSymbolicLink(at: alias, withDestinationURL: config)
        assertGlobal(config, home: home, environment: ["CODEX_HOME": alias.path])
        assertGlobal(project, home: home, environment: ["CODEX_HOME": alias.path])
        try fm.createSymbolicLink(at: home.appendingPathComponent(".codex"), withDestinationURL: config)
        assertGlobal(project, home: home)
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: config.path).isEmpty)
    }

    func testHookOutputAndRefusalToOverwrite() throws {
        let fm = FileManager.default
        let root = try scratchDirectory()
        let home = try scratchDirectory()
        try ProjectHook.install(in: root, home: home, environment: [:])
        let file = root.appendingPathComponent(".codex/hooks.json")
        let saved = try Data(contentsOf: file)
        let payload = try XCTUnwrap(try JSONSerialization.jsonObject(with: saved) as? [String: Any])
        let entries = try XCTUnwrap(payload["hooks"] as? [String: [[String: [[String: Any]]]]])
        XCTAssertEqual(Set(entries.keys), ["UserPromptSubmit", "PreToolUse"])
        for entry in entries.values {
            let hook = try XCTUnwrap(entry.first?["hooks"]?.first)
            XCTAssertEqual(hook["type"] as? String, "command")
            XCTAssertEqual(hook["command"] as? String, ProjectHook.command)
            XCTAssertNil(hook["async"])
        }
        let marker = Data("keep".utf8)
        try marker.write(to: file)
        XCTAssertThrowsError(try ProjectHook.install(in: root, home: home, environment: [:]))
        XCTAssertEqual(try Data(contentsOf: file), marker)
        let outside = root.appendingPathComponent("another")
        try fm.moveItem(at: root.appendingPathComponent(".codex"), to: outside)
        try fm.createSymbolicLink(at: root.appendingPathComponent(".codex"), withDestinationURL: outside)
        try fm.removeItem(at: outside.appendingPathComponent("hooks.json"))
        XCTAssertThrowsError(try ProjectHook.install(in: root, home: home, environment: [:]))
        XCTAssertFalse(fm.fileExists(atPath: outside.appendingPathComponent("hooks.json").path))
    }
}
