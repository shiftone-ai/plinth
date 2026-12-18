import AppKit
import Foundation
import XCTest
import XCUIAutomation

extension KioskWorkflowUITests {
  @MainActor func testUnlockPasswordVisibilityKeepsKeyboardFocus() async throws {
    let app = try await biometricFixture(result: "failed")
    app.typeText("plinth-biometric")
    app.buttons["unlock-password-visibility"].click()
    let revealed = app.textFields["unlock-passcode"]
    XCTAssertTrue(revealed.waitForExistence(timeout: 10))
    app.typeText("-ui-passcode")
    XCTAssertEqual(revealed.value as? String, "plinth-biometric-ui-passcode")
    app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
    XCTAssertTrue(app.buttons["start-exhibition"].waitForExistence(timeout: 10))
  }

  @MainActor func testBiometricUnlockSuccess() async throws {
    let app = try await biometricFixture(result: "succeeded")
    app.buttons["verify-biometric"].click()
    XCTAssertTrue(app.buttons["start-exhibition"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.secureTextFields["unlock-passcode"].exists)
  }

  @MainActor func testBiometricUnlockFailureKeepsPasswordAvailable() async throws {
    let app = try await biometricFixture(result: "failed")
    app.buttons["verify-biometric"].click()
    XCTAssertTrue(app.staticTexts["biometric-unlock-failed"].waitForExistence(timeout: 10))
    try await unlockWithPassword(app)
  }

  @MainActor func testBiometricUnlockCancellationKeepsPasswordAvailable() async throws {
    let app = try await biometricFixture(result: "cancelled")
    app.buttons["verify-biometric"].click()
    let cancel = app.buttons["cancel-biometric-unlock"]
    XCTAssertTrue(cancel.waitForExistence(timeout: 10))
    cancel.click()
    XCTAssertFalse(app.staticTexts["biometric-unlock-failed"].exists)
    try await unlockWithPassword(app)
  }

  @MainActor private func biometricFixture(result: String) async throws -> XCUIApplication {
    guard ProcessInfo.processInfo.environment["PLINTH_DEDICATED_MAC"] == "1" else {
      throw XCTSkip("GUI tests require an explicitly enabled dedicated Mac.")
    }
    continueAfterFailure = false
    let server = try FixtureServer()
    try await server.start()
    let app = XCUIApplication()
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
      "plinth-biometric-ui-\(UUID())")
    app.launchArguments = ["--preview", "-AppleLanguages", "(en)"]
    app.launchEnvironment = [
      "PLINTH_TEST_PROFILE_DIRECTORY": directory.path,
      "PLINTH_TEST_CREDENTIAL_SERVICE": "ai.shiftone.plinth.tests.\(UUID().uuidString)",
      "PLINTH_TEST_BIOMETRIC_RESULT": result,
    ]
    addTeardownBlock {
      await MainActor.run {
        app.terminate()
        server.stop()
        try? FileManager.default.removeItem(at: directory)
      }
    }
    app.launch()
    await configureBiometricExhibition(app, origin: server.origin)
    app.typeKey("k", modifierFlags: [.command, .option, .shift])
    let password = app.secureTextFields["unlock-passcode"]
    XCTAssertTrue(password.waitForExistence(timeout: 10))
    let biometric = app.buttons["verify-biometric"]
    XCTAssertTrue(biometric.waitForExistence(timeout: 10))
    XCTAssertEqual(biometric.label, "Unlock with Touch ID")
    let visibility = app.buttons["unlock-password-visibility"]
    XCTAssertTrue(visibility.exists)
    XCTAssertGreaterThanOrEqual(visibility.frame.minX, password.frame.maxX)
    XCTAssertGreaterThanOrEqual(biometric.frame.minX, visibility.frame.maxX)
    XCTAssertLessThan(biometric.frame.minX - visibility.frame.maxX, 20)
    XCTAssertLessThan(abs(biometric.frame.midY - password.frame.midY), 20)
    return app
  }

  @MainActor private func configureBiometricExhibition(_ app: XCUIApplication, origin: String)
    async
  {
    let start = app.buttons["start-exhibition"]
    XCTAssertTrue(start.waitForExistence(timeout: 10))
    replaceBiometricFixture(app.textFields["start-url"], with: origin + "/home")
    app.buttons["add-origin"].click()
    replaceBiometricFixture(app.textFields["origin-1"], with: origin)
    app.switches["allow-http"].click()
    let setup = app.secureTextFields["setup-passcode"]
    if !setup.isHittable { app.scrollViews.firstMatch.scroll(byDeltaX: 0, deltaY: -800) }
    replaceBiometricFixture(setup, with: "plinth-biometric-ui-passcode")
    app.buttons["save-passcode"].click()
    let toggle = app.switches["biometric-unlock"]
    if !toggle.isHittable { app.scrollViews.firstMatch.scroll(byDeltaX: 0, deltaY: -500) }
    let available = expectation(
      for: NSPredicate(format: "enabled == true"), evaluatedWith: toggle)
    await fulfillment(of: [available], timeout: 10)
    toggle.click()
    let save = app.buttons["save-profile"]
    let canSave = expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: save)
    await fulfillment(of: [canSave], timeout: 10)
    save.click()
    let canStart = expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: start)
    await fulfillment(of: [canStart], timeout: 10)
    start.click()
    await waitFor(app.webViews.links["Allowed"], timeout: 10)
  }

  @MainActor private func unlockWithPassword(_ app: XCUIApplication) async throws {
    let password = app.secureTextFields["unlock-passcode"]
    XCTAssertTrue(password.exists)
    replaceBiometricFixture(password, with: "plinth-biometric-ui-passcode")
    app.buttons["verify-passcode"].click()
    XCTAssertTrue(app.buttons["start-exhibition"].waitForExistence(timeout: 10))
  }

  @MainActor private func replaceBiometricFixture(_ element: XCUIElement, with value: String) {
    element.click()
    element.typeKey("a", modifierFlags: .command)
    element.typeText(value)
  }
}
