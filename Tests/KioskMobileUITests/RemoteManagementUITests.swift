import Foundation
import UIKit
import XCTest
import XCUIAutomation

extension MobileWorkflowUITests {
  @MainActor func testRemoteManagementLanguagesAndVoiceOver() async throws {
    guard #available(iOS 27.0, *) else {
      throw XCTSkip("VoiceOver UI testing requires iOS 27")
    }
    continueAfterFailure = false
    let cases = [
      ("en", "Other devices", "Edit settings"),
      ("ja", "ほかの端末", "設定を編集"),
      ("ko", "다른 기기", "설정 편집"),
      ("zh-Hans", "其他设备", "编辑设置"),
    ]
    for (language, otherDevices, editSettings) in cases {
      let app = remoteApplication(language: language)
      let voiceOver = XCUIDevice.shared.voiceOverService
      defer {
        try? voiceOver.disable()
        app.terminate()
      }
      let tabs = app.segmentedControls["management-device-tab"]
      XCTAssertTrue(tabs.waitForExistence(timeout: 10), app.debugDescription)
      tabs.buttons[otherDevices].tap()
      let device = app.buttons["remote-device-00000000-0000-0000-0000-000000000060"]
      XCTAssertTrue(device.waitForExistence(timeout: 10), app.debugDescription)
      device.tap()
      let edit = app.buttons["remote-edit-start-url"]
      reach(edit, app: app)
      XCTAssertTrue(edit.waitForExistence(timeout: 10), app.debugDescription)
      XCTAssertEqual(edit.label, editSettings)
      attach(app, "remote-management-\(language)")

      try voiceOver.enable()
      XCTAssertTrue(voiceOver.isEnabled)
      app.activate()
      var speech: [String] = []
      for _ in 0..<80 {
        let utterance = try voiceOver.moveForward().utterance
        speech.append(utterance)
        if speech.contains(where: { $0.contains(editSettings) }) { break }
      }
      try voiceOver.disable()
      XCTAssertTrue(
        speech.contains { $0.contains(editSettings) },
        speech.joined(separator: " | "))
    }
  }

  @MainActor func testApprovedDeviceCanEnterANewRegistrationCode() {
    continueAfterFailure = false
    let app = remoteApplication()
    defer { app.terminate() }
    let tabs = app.segmentedControls["management-device-tab"]
    XCTAssertTrue(tabs.waitForExistence(timeout: 10), app.debugDescription)
    tabs.buttons["Other devices"].tap()
    let device = app.buttons["remote-device-00000000-0000-0000-0000-000000000060"]
    XCTAssertTrue(device.waitForExistence(timeout: 10), app.debugDescription)
    device.tap()
    let pairAgain = app.buttons["Pair again"]
    XCTAssertTrue(pairAgain.waitForExistence(timeout: 10), app.debugDescription)
    reach(pairAgain, app: app)
    pairAgain.tap()
    let input = app.textFields["remote-pairing-input"]
    XCTAssertTrue(input.waitForExistence(timeout: 10), app.debugDescription)
    input.tap()
    input.typeText("12345678")
    let request = app.buttons["remote-request-access"]
    XCTAssertTrue(request.isEnabled, app.debugDescription)
    attach(app, "remote-pair-again")
  }

  @MainActor func testRemoteStartURLEditShowsTheTargetSaveResult() async throws {
    continueAfterFailure = false
    let app = remoteApplication()
    defer { app.terminate() }

    let tabs = app.segmentedControls["management-device-tab"]
    XCTAssertTrue(tabs.waitForExistence(timeout: 10), app.debugDescription)
    tabs.buttons["Other devices"].tap()
    let device = app.buttons["remote-device-00000000-0000-0000-0000-000000000060"]
    XCTAssertTrue(device.waitForExistence(timeout: 10), app.debugDescription)
    attach(app, "remote-devices-list")
    device.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
    let edit = app.buttons["remote-edit-start-url"]
    reach(edit, app: app)
    XCTAssertTrue(edit.waitForExistence(timeout: 10), app.debugDescription)
    edit.tap()

    let field = app.textFields["remote-start-url"]
    XCTAssertTrue(field.waitForExistence(timeout: 10), app.debugDescription)
    field.tap()
    field.typeText(
      String(
        repeating: XCUIKeyboardKey.delete.rawValue,
        count: "https://example.com/home".count + 2) + "https://example.com/next")
    try await value(field, equals: "https://example.com/next")
    field.typeText("\n")
    let review = app.buttons["Review change"]
    reach(review, app: app)
    XCTAssertTrue(review.isEnabled)
    review.tap()
    let save = app.buttons["remote-save-start-url"]
    reach(save, app: app)
    let target = app.descendants(matching: .any)["remote-review-device"]
    XCTAssertTrue(target.label.contains("Gallery iPad"), app.debugDescription)
    save.tap()
    let result = app.staticTexts["remote-command-status"]
    waitForStatus(result, containing: "Accepted by device")
    waitForStatus(result, containing: "Saved on device")
    let savedURL = app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS %@", "https://example.com/next")
    ).firstMatch
    XCTAssertTrue(savedURL.exists, app.debugDescription)
    attach(app, "remote-start-url-saved-on-target")
  }

  @MainActor func testOtherDevicesTabWithoutLocalExhibitionSetup() async throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchEnvironment["PLINTH_TEST_CREDENTIAL_SERVICE"] =
      "ai.shiftone.plinth.tests.\(UUID().uuidString)"
    app.launchEnvironment["PLINTH_TEST_ISOLATED_CREDENTIALS"] = "1"
    app.launch()
    defer { app.terminate() }

    let tabs = app.segmentedControls["management-device-tab"]
    XCTAssertTrue(tabs.waitForExistence(timeout: 10), app.debugDescription)
    tabs.buttons["Other devices"].tap()
    XCTAssertTrue(
      app.collectionViews["remote-devices"].waitForExistence(timeout: 10),
      app.debugDescription)
    XCTAssertTrue(app.buttons["remote-refresh"].exists)
    attach(app, "other-devices-without-local-setup")

    tabs.buttons["This device"].tap()
    XCTAssertTrue(app.textFields["start-url"].waitForExistence(timeout: 10))
  }

  @MainActor func testRemoteInteractionSettingsSaveWithoutChangingTheStartURL() async throws {
    continueAfterFailure = false
    let app = remoteApplication()
    defer { app.terminate() }
    try await exists(app.segmentedControls["management-device-tab"])
    app.segmentedControls["management-device-tab"].buttons["Other devices"].tap()
    let device = app.buttons["remote-device-00000000-0000-0000-0000-000000000060"]
    try await exists(device)
    device.tap()
    let edit = app.buttons["remote-edit-start-url"]
    reach(edit, app: app)
    edit.tap()
    let scroll = app.switches["Allow scrolling"]
    reach(scroll, app: app)
    XCTAssertEqual(scroll.value as? String, "0")
    scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
    try await value(scroll, equals: "1")
    let timeout = app.textFields["Seconds until idle return"]
    reach(timeout, app: app)
    timeout.tap()
    timeout.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "121\n")
    try await value(timeout, equals: "121")
    let review = app.buttons["Review change"]
    reach(review, app: app)
    XCTAssertTrue(review.isEnabled, app.debugDescription)
    review.tap()
    let save = app.buttons["remote-save-start-url"]
    reach(save, app: app)
    let target = app.descendants(matching: .any)["remote-review-device"]
    XCTAssertTrue(target.label.contains("Gallery iPad"), app.debugDescription)
    attach(app, "remote-interaction-review")
    save.tap()
    waitForStatus(app.staticTexts["remote-command-status"], containing: "Saved on device")
    reach(edit, app: app)
    edit.tap()
    XCTAssertEqual(app.textFields["remote-start-url"].value as? String, "https://example.com/home")
    reach(scroll, app: app)
    XCTAssertEqual(scroll.value as? String, "1")
    reach(timeout, app: app)
    XCTAssertEqual(Double(timeout.value as? String ?? ""), 121)
    attach(app, "remote-interaction-saved")
  }

  @MainActor private func remoteApplication(language: String = "en") -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-AppleLanguages", "(\(language))"]
    app.launchEnvironment["PLINTH_TEST_CREDENTIAL_SERVICE"] =
      "ai.shiftone.plinth.tests.\(UUID().uuidString)"
    app.launchEnvironment["PLINTH_TEST_ISOLATED_CREDENTIALS"] = "1"
    app.launchEnvironment["PLINTH_TEST_REMOTE_FIXTURE"] = "1"
    app.launch()
    return app
  }

  @MainActor private func waitForStatus(_ element: XCUIElement, containing text: String) {
    let expectation = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "label CONTAINS %@", text),
      object: element)
    XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 10), .completed)
  }
}
