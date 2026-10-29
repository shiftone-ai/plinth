import Foundation
import XCTest
import XCUIAutomation

extension MobileWorkflowUITests {
  @MainActor func testURLReturnKeepsTheLastTypedCharacter() async throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-AppleLanguages", "(en)"]
    app.launchEnvironment["PLINTH_TEST_CREDENTIAL_SERVICE"] =
      "ai.shiftone.plinth.tests.url-return.\(UUID().uuidString)"
    app.launchEnvironment["PLINTH_TEST_ISOLATED_CREDENTIALS"] = "1"
    addTeardownBlock { app.terminate() }
    app.launch()
    if app.buttons["shared-url-cancel"].exists {
      app.buttons["shared-url-cancel"].tap()
    }
    let field = app.textFields["start-url"]
    try await exists(field)
    let expected = "http://127.0.0.1:64367/home"
    field.tap()
    field.typeText(expected + "\n")
    attach(app, "url-after-immediate-return")
    try await value(field, equals: expected)
  }

  @MainActor func testSafariURLReachesTheSelectedDraftBeforeSaving() async throws {
    try await exerciseSafariSharedURL(.save)
  }

  @MainActor func testSafariURLPreservesUnsavedChangesAndCanResumeReview() async throws {
    try await exerciseSafariSharedURL(.reviewUnsaved)
  }

  @MainActor func testCancellingSafariURLTransferPreservesSavedConfiguration() async throws {
    try await exerciseSafariSharedURL(.cancelTransfer)
  }

  @MainActor func testChangingSharedURLTargetWaitsForDiscardConfirmation() async throws {
    try await exerciseSafariSharedURL(.changeTarget)
  }

  @MainActor func testSafariURLUsesTheRemoteReviewAndTargetSaveResult() async throws {
    try await exerciseSafariSharedURL(.remoteSave)
  }

  private enum SharedURLScenario {
    case save, reviewUnsaved, cancelTransfer, changeTarget, remoteSave, cancelReview
  }

  @MainActor func testSharedURLReviewEnglishAndVoiceOver() async throws {
    try await exerciseSafariSharedURL(.cancelReview, language: "en")
  }

  @MainActor func testSharedURLReviewJapaneseAndVoiceOver() async throws {
    try await exerciseSafariSharedURL(.cancelReview, language: "ja")
  }

  @MainActor func testSharedURLReviewKoreanAndVoiceOver() async throws {
    try await exerciseSafariSharedURL(.cancelReview, language: "ko")
  }

  @MainActor func testSharedURLReviewChineseAndVoiceOver() async throws {
    try await exerciseSafariSharedURL(.cancelReview, language: "zh-Hans")
  }

  @MainActor private func exerciseSafariSharedURL(
    _ scenario: SharedURLScenario, language: String = "en"
  ) async throws {
    continueAfterFailure = false
    let server = try FixtureServer()
    let path =
      scenario == .reviewUnsaved
      ? "/shared?access=" + String(repeating: "a", count: 320) + "&end=fixture"
      : "/shared?access=fixture"
    server.resources[path] = (
      "text/html; charset=utf-8",
      Data(
        "<html><head><meta name='viewport' content='width=device-width'></head><body><h1>Shared fixture</h1></body></html>"
          .utf8)
    )
    try await server.start()
    let app = XCUIApplication()
    app.launchArguments = ["-AppleLanguages", "(\(language))"]
    app.launchEnvironment["PLINTH_TEST_CREDENTIAL_SERVICE"] =
      "ai.shiftone.plinth.tests.shared-url.\(UUID().uuidString)"
    app.launchEnvironment["PLINTH_TEST_ISOLATED_CREDENTIALS"] = "1"
    if scenario == .changeTarget || scenario == .remoteSave {
      app.launchEnvironment["PLINTH_TEST_REMOTE_FIXTURE"] = "1"
    }
    let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
    addTeardownBlock {
      MainActor.assumeIsolated {
        if safari.buttons["share-extension-cancel"].exists {
          safari.buttons["share-extension-cancel"].tap()
        }
        app.activate()
        if app.buttons["shared-url-confirm-target-change"].exists {
          app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.12)).tap()
        }
        if app.buttons["shared-url-cancel"].exists && app.buttons["shared-url-cancel"].isHittable {
          app.buttons["shared-url-cancel"].tap()
        }
        app.terminate()
        safari.terminate()
        server.stop()
      }
    }
    app.launch()
    let pending = app.buttons["shared-url-cancel"]
    if pending.waitForExistence(timeout: 3) { pending.tap() }
    try await exists(app.textFields["start-url"])
    let originalURL = server.origin + "/home"
    let candidate = server.origin + path + "#part"
    app.textFields["start-url"].tap()
    app.textFields["start-url"].typeText(originalURL + "\n")
    try await value(app.textFields["start-url"], equals: originalURL)
    let http = app.switches["allow-http"]
    reach(http, app: app)
    http.switches.firstMatch.tap()
    let setup = app.secureTextFields["setup-passcode"]
    reach(setup, app: app)
    setup.tap()
    setup.typeText("plinth-url-passcode")
    try await secureValue(setup, count: "plinth-url-passcode".count)
    setup.typeText("\n")
    app.buttons["save-passcode"].tap()
    let save = app.buttons["save-profile"]
    try await enabled(save)
    save.tap()
    try await enabled(app.buttons["start-exhibition"])
    if scenario == .reviewUnsaved {
      sharedURLScrollToEditorTop(app)
      let idle = app.textFields["idle-seconds"]
      reach(idle, app: app)
      idle.tap()
      let old = idle.value as? String ?? ""
      idle.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 2) + "40")
      try await value(idle, equals: "40")
      idle.typeText("\n")
    }

    safari.launch()
    for label in ["Continue", "Not Now", "Continue"] {
      let button = safari.buttons[label]
      if button.exists && button.isHittable { button.tap() }
    }
    let address = safari.textFields.firstMatch
    try await exists(address)
    address.tap()
    let introduction = safari.buttons["Continue"]
    if introduction.waitForExistence(timeout: 1) {
      introduction.tap()
      address.tap()
    }
    let active = safari.textFields.matching(
      NSPredicate(format: "identifier CONTAINS %@", "isActive=true")
    ).firstMatch
    if active.exists {
      active.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    } else {
      address.tap()
    }
    safari.typeKey("a", modifierFlags: .command)
    safari.typeText(candidate + "\n")
    try await exists(safari.webViews.staticTexts["Shared fixture"], timeout: 20)
    attach(safari, "shared-url-safari-page")
    let share = safari.buttons["Share"]
    if !share.exists {
      safari.buttons["Page Menu"].tap()
    }
    try await exists(share)
    share.tap()
    let more = safari.cells["View More"]
    let action = safari.descendants(matching: .any).matching(identifier: "Set This URL in Plinth")
      .firstMatch
    let available = expectation(
      for: NSPredicate { _, _ in
        MainActor.assumeIsolated {
          (action.exists && action.isHittable) || (more.exists && more.isHittable)
        }
      }, evaluatedWith: nil)
    await fulfillment(of: [available], timeout: 20)
    let sharedScreen = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    sharedScreen.name = "shared-url-safari-share-sheet"
    sharedScreen.lifetime = .keepAlways
    add(sharedScreen)
    if !action.exists || !action.isHittable { more.tap() }
    try await exists(action)
    action.tap()
    let ready = safari.staticTexts["share-extension-ready"]
    try await exists(ready, timeout: 15)
    attach(safari, "shared-url-extension-ready")
    if scenario == .reviewUnsaved {
      safari.descendants(matching: .any).matching(identifier: "share-extension-expand").firstMatch
        .tap()
      safari.swipeUp()
      attach(safari, "shared-url-extension-full-url")
    }
    if scenario == .cancelTransfer {
      safari.buttons["share-extension-cancel"].tap()
      app.activate()
      sharedURLScrollToEditorTop(app)
      try await value(app.textFields["start-url"], equals: originalURL)
      XCTAssertFalse(app.staticTexts["shared-url-value"].exists)
      attach(app, "shared-url-cancelled-configuration")
      app.terminate()
      app.launch()
      try await exists(app.webViews.staticTexts["/home"], timeout: 20)
      XCTAssertFalse(app.staticTexts["shared-url-value"].exists)
      return
    }
    safari.buttons["share-extension-done"].tap()
    app.activate()
    let unlock = app.buttons["shared-url-unlock"]
    if unlock.waitForExistence(timeout: 5) { unlock.tap() }
    if app.secureTextFields["unlock-passcode"].exists {
      app.secureTextFields["unlock-passcode"].tap()
      app.secureTextFields["unlock-passcode"].typeText("plinth-url-passcode")
      app.buttons["verify-passcode"].tap()
    }
    try await exists(app.buttons["shared-url-this-device"])
    if scenario == .cancelReview {
      if #available(iOS 27.0, *) {
        let labels = ["en": "This device", "ja": "この端末", "ko": "이 기기", "zh-Hans": "本设备"]
        let expected = try XCTUnwrap(labels[language])
        XCTAssertEqual(app.buttons["shared-url-this-device"].label, expected)
        let service = XCUIDevice.shared.voiceOverService
        defer { try? service.disable() }
        try service.enable()
        var speech: [String] = []
        for _ in 0..<50 {
          speech.append(try service.moveForward().utterance)
          if speech.contains(where: { $0.contains(expected) }) { break }
        }
        XCTAssertTrue(speech.contains { $0.contains(expected) }, speech.joined(separator: " | "))
        try service.disable()
      }
      app.buttons["shared-url-this-device"].tap()
      attach(app, "shared-url-review-\(language)")
      app.buttons["shared-url-cancel"].tap()
      return
    }
    if scenario == .remoteSave {
      let device = app.buttons["shared-url-device-00000000-0000-0000-0000-000000000060"]
      try await exists(device)
      device.tap()
      app.buttons["shared-url-read-settings"].tap()
    } else {
      app.buttons["shared-url-this-device"].tap()
    }
    if scenario == .changeTarget {
      let other = app.buttons.matching(
        NSPredicate(format: "identifier BEGINSWITH %@", "shared-url-device-")
      ).firstMatch
      try await exists(other)
      other.tap()
      let confirm = app.buttons.matching(identifier: "shared-url-confirm-target-change").firstMatch
      try await exists(confirm)
      attach(app, "shared-url-target-change-confirmation")
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.12)).tap()
      let dismissed = expectation(
        for: NSPredicate(format: "exists == false"), evaluatedWith: confirm)
      await fulfillment(of: [dismissed], timeout: 5)
      XCTAssertEqual(app.staticTexts["shared-url-value"].label, candidate)
      other.tap()
      try await exists(confirm)
      confirm.tap()
      sharedURLScrollToEditorTop(app)
      try await value(app.textFields["start-url"], equals: originalURL)
      XCTAssertFalse(app.staticTexts["shared-url-value"].exists)
      attach(app, "shared-url-target-change-discarded")
      return
    }
    if scenario == .reviewUnsaved {
      app.buttons["shared-url-review-draft"].tap()
      try await exists(app.buttons["shared-url-resume"])
      sharedURLScrollToEditorTop(app)
      let idle = app.textFields["idle-seconds"]
      reach(idle, app: app)
      try await value(idle, equals: "40")
      attach(app, "shared-url-unsaved-draft-banner")
      app.buttons["Discard changes"].tap()
      let discard = app.buttons.matching(identifier: "confirm-discard-changes").firstMatch
      if discard.exists {
        discard.tap()
      }
      app.buttons["shared-url-resume"].tap()
      try await exists(app.staticTexts["shared-url-value"])
      XCTAssertEqual(app.staticTexts["shared-url-value"].label, candidate)
      app.descendants(matching: .any).matching(identifier: "shared-url-expand").firstMatch.tap()
      attach(app, "shared-url-main-full-url")
    }
    let item = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH %@", "shared-url-item-")
    ).firstMatch
    reach(item, app: app)
    item.tap()
    attach(app, "shared-url-device-and-item")
    reach(app.buttons["shared-url-apply"], app: app)
    app.buttons["shared-url-apply"].tap()
    attach(app, "shared-url-returned-to-editor")
    if scenario == .remoteSave {
      reach(app.textFields["remote-start-url"], app: app)
      try await value(app.textFields["remote-start-url"], equals: candidate)
      let http = app.switches["Allow HTTP"].firstMatch
      reach(http, app: app)
      http.switches.firstMatch.tap()
      let review = app.buttons["Review change"]
      reach(review, app: app)
      try await enabled(review)
      review.tap()
      let remoteSave = app.buttons["remote-save-start-url"]
      reach(remoteSave, app: app)
      attach(app, "shared-url-remote-review")
      remoteSave.tap()
      let result = app.staticTexts["remote-save-progress"]
      waitForStatus(result, containing: "Saved on device")
      attach(app, "shared-url-remote-saved")
      app.segmentedControls["management-device-tab"].buttons["This device"].tap()
      sharedURLScrollToEditorTop(app)
      try await value(app.textFields["start-url"], equals: originalURL)
      return
    }
    sharedURLScrollToEditorTop(app)
    try await exists(app.textFields["start-url"])
    try await value(app.textFields["start-url"], equals: candidate)
    attach(app, "shared-url-draft-before-save")
    try await enabled(save)
    save.tap()
    try await enabled(app.buttons["start-exhibition"])
    app.buttons["start-exhibition"].tap()
    try await exists(app.webViews.staticTexts["Shared fixture"], timeout: 20)
    attach(app, "shared-url-saved-exhibition")
  }

  @MainActor private func sharedURLScrollToEditorTop(
    _ app: XCUIApplication, identifier: String = "start-url"
  ) {
    for _ in 0..<5
    where !app.textFields[identifier].exists || !app.textFields[identifier].isHittable {
      app.collectionViews.firstMatch.swipeDown()
    }
  }
}
