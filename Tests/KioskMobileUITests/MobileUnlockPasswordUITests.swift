import Foundation
import XCTest
import XCUIAutomation

extension MobileWorkflowUITests {
  @MainActor func testUnlockPasswordVisibilityResetsAfterLeavingUnlock() async throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-AppleLanguages", "(en)"]
    app.launchEnvironment["PLINTH_TEST_CREDENTIAL_SERVICE"] =
      "ai.shiftone.plinth.tests.\(UUID().uuidString)"
    app.launchEnvironment["PLINTH_TEST_ISOLATED_CREDENTIALS"] = "1"
    app.launch()
    defer { app.terminate() }

    let start = app.buttons["start-exhibition"]
    let password = String(UUID().uuidString.prefix(12))
    try await configurePassword(password, app: app)
    start.tap()
    let requestUnlock = app.buttons["request-unlock"]
    try await exists(requestUnlock)
    requestUnlock.tap()
    let secure = app.secureTextFields["unlock-passcode"]
    let visible = app.textFields["unlock-passcode"]
    let visibility = app.buttons["unlock-password-visibility"]
    try await exists(secure)
    let prefix = String(password.dropLast())
    secure.typeText(prefix)
    try await secureValue(secure, count: prefix.count)
    attach(app, "unlock-password-hidden")

    XCTAssertEqual(visibility.label, "Show password")
    visibility.tap()
    try await value(visible, equals: prefix)
    visible.typeText(String(password.suffix(1)))
    try await value(visible, equals: password)
    attach(app, "unlock-password-visible")

    XCTAssertEqual(visibility.label, "Hide password")
    visibility.tap()
    try await secureValue(secure, count: password.count)
    visibility.tap()
    app.buttons["cancel-unlock"].tap()
    try await exists(requestUnlock)
    requestUnlock.tap()
    try await exists(secure)
    secure.typeText(password)
    visibility.tap()
    try await value(visible, equals: password)
    app.buttons["verify-passcode"].tap()
    try await exists(start)

    start.tap()
    try await exists(requestUnlock)
    requestUnlock.tap()
    try await exists(secure)
  }

  @MainActor private func configurePassword(_ password: String, app: XCUIApplication) async throws {
    let url = app.textFields["start-url"]
    try await exists(url)
    url.tap()
    url.typeText("https://example.com\n")
    let collection = app.collectionViews.firstMatch
    let setup = app.secureTextFields["setup-passcode"]
    for _ in 0..<12 where !setup.isHittable {
      let from = collection.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
      let destination = collection.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
      from.press(forDuration: 0.05, thenDragTo: destination)
    }
    setup.tap()
    setup.typeText(password)
    try await secureValue(setup, count: password.count)
    setup.typeText("\n")
    let savePassword = app.buttons["save-passcode"]
    reach(savePassword, app: app)
    savePassword.tap()
    let save = app.buttons["save-profile"]
    try await enabled(save)
    save.tap()
    try await enabled(app.buttons["start-exhibition"])
  }
}
