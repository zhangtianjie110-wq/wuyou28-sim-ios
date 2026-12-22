import XCTest

final class LockShots: XCTestCase {
    private func shot(_ name: String) {
        let look = (try? String(contentsOfFile: "/tmp/shots/look", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "x"
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/shots/\(look)-\(name).png"))
    }
    @MainActor private func round(_ name: String) {
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCUIDevice.shared.press(.home); sleep(3)
        shot(name + "-compact")
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.035)).press(forDuration: 1.5); sleep(1)
        shot(name + "-expanded")
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).tap(); sleep(2)
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton")); sleep(3)
        XCUIDevice.shared.press(.home); sleep(3)
        shot(name + "-lock")
        let allow = board.buttons["Allow"]
        if allow.exists { allow.tap(); sleep(2); shot(name + "-lock2") }
        board.swipeUp(); sleep(2)
        XCUIDevice.shared.press(.home); sleep(1)
    }
    @MainActor func testShots() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "home", "lock"]
        let start = Date()
        func until(_ t: Double) { let left = t - Date().timeIntervalSince(start); print("SHOT at", Date().timeIntervalSince(start)); if left > 0 { Thread.sleep(forTimeInterval: left) } }
        app.launch(); sleep(5)
        round("run")
        until(90)
        round("zero")
        until(175)
        round("stale")
        for name in ["late", "maint"] {
            app.launchArguments = ["-shot", name, "lock"]; app.launch(); sleep(5)
            round(name)
        }
    }
}
