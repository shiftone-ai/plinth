import AppKit
import Foundation
import XCTest
import XCUIAutomation

extension KioskWorkflowUITests {
  @MainActor func testOperatorShortcutReturnsTheExhibitionToItsStartPage() async throws {
    let environment = ProcessInfo.processInfo.environment
    guard environment["PLINTH_SHORTCUT_RESET"] == "1",
      environment["PLINTH_DEDICATED_MAC"] == "1",
      environment["PLINTH_TEST_MAC_BUNDLE_ID"]?.hasPrefix("ai.shiftone.plinth.tests.") == true
    else {
      throw XCTSkip("Requires an operator or automation to run the Reset Exhibition shortcut.")
    }
    continueAfterFailure = false

    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
      "plinth-shortcut-ui-\(UUID())")
    let server = try FixtureServer()
    try await server.start()
    let resetTimeout = environment["PLINTH_SHORTCUT_WAIT_SECONDS"].flatMap(TimeInterval.init) ?? 60
    let locksPresentation = environment["PLINTH_OS_PRESENTATION_TESTS"] == "1"
    let app = XCUIApplication()
    app.launchArguments = ["-AppleLanguages", "(en)"] + (locksPresentation ? [] : ["--preview"])
    app.launchEnvironment = [
      "PLINTH_TEST_PROFILE_DIRECTORY": directory.path,
      "PLINTH_TEST_CREDENTIAL_SERVICE": "ai.shiftone.plinth.tests.\(UUID().uuidString)",
      "PLINTH_DEDICATED_MAC": "1",
      "PLINTH_TEST_OS_PRESENTATION": locksPresentation ? "1" : "0",
    ]
    addTeardownBlock {
      await MainActor.run {
        Self.forceTerminateTestApplication()
        server.stop()
        try? FileManager.default.removeItem(at: directory)
      }
    }
    app.launch()
    let start = await configureAndStart(
      app, origin: server.origin, passcode: "plinth-shortcut-passcode", idleSeconds: "900")

    let allowed = app.webViews.links["Allowed"]
    await waitFor(allowed, timeout: 10)
    let exhibitionFrame = app.webViews.firstMatch.frame
    allowed.click()
    await waitFor(page("/allowed", in: app), timeout: 10)
    attach(app, name: "before-shortcut-reset")

    print("PLINTH_READY_FOR_SHORTCUT unlock=⌘⌥⇧K passcode=plinth-shortcut-passcode")
    await waitFor(page("/home", in: app), timeout: resetTimeout)
    attach(app, name: "after-shortcut-reset")
    XCTAssertEqual(app.state, .runningForeground)
    XCTAssertEqual(app.webViews.firstMatch.frame, exhibitionFrame)
    XCTAssertFalse(app.secureTextFields["unlock-passcode"].exists)
    XCTAssertFalse(start.exists)
  }

  @MainActor private static func forceTerminateTestApplication() {
    guard let identifier = ProcessInfo.processInfo.environment["PLINTH_TEST_MAC_BUNDLE_ID"],
      identifier.hasPrefix("ai.shiftone.plinth.tests.")
    else { return }
    for application in NSRunningApplication.runningApplications(withBundleIdentifier: identifier) {
      application.forceTerminate()
    }
  }

  @MainActor private func page(_ path: String, in app: XCUIApplication) -> XCUIElement {
    app.webViews.descendants(matching: .any).matching(
      NSPredicate(format: "label == %@ OR value == %@", path, path)
    ).firstMatch
  }
}
