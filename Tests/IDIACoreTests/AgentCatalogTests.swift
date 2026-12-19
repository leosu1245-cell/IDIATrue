import XCTest
import IDIACore

final class AgentCatalogTests: XCTestCase {
    private let chat = URL(fileURLWithPath: "/Applications/ChatGPT.app")
    private let buddy = URL(fileURLWithPath: "/Applications/WorkBuddy.app")

    func testFreshInstallAndLaterDiscovery() {
        XCTAssertEqual(TargetApp.visible(installed: [:], choices: [], automatic: true), [])
        let apps = TargetApp.visible(installed: [.codex: chat, .workBuddy: buddy], choices: [], automatic: true)
        XCTAssertEqual(apps.map(\.name), ["WorkBuddy", "ChatGPT · Codex"])
        XCTAssertTrue(apps.allSatisfy(\.enabled))
        XCTAssertNil(DesktopAgent(rawValue: "com.tencent.workbuddy.mac.other"))
        XCTAssertNil(DesktopAgent(rawValue: "com.openai.codex.cli"))
        XCTAssertNil(DesktopAgent(rawValue: "com.apple.Safari"))
        XCTAssertEqual(DesktopAgent.cursor.label(for: URL(fileURLWithPath: "/Applications/Grok Build.app")), "Grok Build")
    }

    func testLegacyChoicesSurviveUpgradeRemovalAndReinstall() throws {
        let data = Data(#"[{"id":"com.tencent.workbuddy.mac","name":"WorkBuddy","enabled":false},{"id":"local.writer","name":"Writer","enabled":true}]"#.utf8)
        let prefs = try JSONDecoder().decode([TargetApp].self, from: data)
        XCTAssertEqual(TargetApp.visible(installed: [:], choices: prefs, automatic: true), [prefs[1]])
        let apps = TargetApp.visible(installed: [.workBuddy: buddy, .codex: chat], choices: prefs, automatic: true)
        XCTAssertEqual(apps.map(\.enabled), [false, true, true])
        let paused = TargetApp.visible(installed: [.workBuddy: buddy, .codex: chat], choices: prefs, automatic: false)
        XCTAssertEqual(paused.map(\.enabled), [false, false, true])
    }

    func testNoTagsRequiredForDefaults() {
        let hits = ScannerEngine().scan("电话 13800001234，邮箱 demo@example.org，身份证 11010119900101123X，密码：sample-secret")
        XCTAssertEqual(hits.map(\.kind), ["phone", "email", "id", "secret"])
    }
}
