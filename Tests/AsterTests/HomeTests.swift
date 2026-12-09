import AsterStorage
import XCTest

final class HomeSettingsTests: XCTestCase {
    private func decode(_ json: String) throws -> AsterSettings {
        try JSONDecoder().decode(AsterSettings.self, from: Data(json.utf8))
    }

    func testDefaultsLiveInTheTouchBarAndStandOnTheDock() throws {
        let s = try decode("{}")
        XCTAssertEqual(s.home, .auto)
        XCTAssertEqual(s.floatingPlacement, .dock)
        XCTAssertEqual(s.dockPosition, 0.62)
    }

    func testOlderSettingsFilesMigrate() throws {
        XCTAssertEqual(try decode(#"{"touchBarEnabled": false}"#).home, .dock)
        XCTAssertEqual(try decode(#"{"floatingMode": "always"}"#).home, .both)
        XCTAssertEqual(try decode(#"{"floatingMode": "never"}"#).home, .touchBar)
        XCTAssertEqual(try decode(#"{"floatingMode": "auto"}"#).home, .auto)
    }

    func testExplicitHomeWinsAndPositionIsClamped() throws {
        let s = try decode(#"{"home": "both", "touchBarEnabled": false, "dockPosition": 7, "floatingPlacement": "free"}"#)
        XCTAssertEqual(s.home, .both)
        XCTAssertEqual(s.dockPosition, 1)
        XCTAssertEqual(s.floatingPlacement, .free)
    }
}
