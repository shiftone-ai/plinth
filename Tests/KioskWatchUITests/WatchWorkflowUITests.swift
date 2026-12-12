import XCTest
import XCUIAutomation

final class WatchWorkflowUITests: XCTestCase {
  private enum WaitFailure: Error { case timedOut }
  @MainActor func testLargestTextKeepsStatusAndConfirmationReadable() async throws {
    continueAfterFailure = false
    let settings = XCUIApplication(bundleIdentifier: "com.apple.NanoSettings")
    settings.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en"]
    settings.launch()
    let display = settings.cells.matching(
      NSPredicate(format: "label CONTAINS[c] %@", "Display")
    ).firstMatch
    for _ in 0..<10 where !display.exists || !display.isHittable {
      settings.swipeUp(velocity: .slow)
    }
    XCTAssertTrue(display.exists)
    display.tap()
    settings.cells["TEXT_SIZE_ID"].tap()
    let slider = settings.sliders.firstMatch
    let originalSize =
      ProcessInfo.processInfo.environment["PLINTH_WATCH_TEXT_SIZE_TO_RESTORE"]
      .flatMap(Double.init).map { CGFloat($0) } ?? slider.normalizedSliderPosition
    addTeardownBlock {
      MainActor.assumeIsolated {
        settings.activate()
        Self.setTextSize(originalSize, slider: slider)
        XCTAssertEqual(slider.normalizedSliderPosition, originalSize, accuracy: 0.01)
      }
    }
    Self.setTextSize(1, slider: slider)
    XCTAssertEqual(slider.normalizedSliderPosition, 1, accuracy: 0.01)
    attach(settings, "watch-text-size-largest")
    let app = XCUIApplication()
    app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en"]
    app.launch()
    addTeardownBlock { MainActor.assumeIsolated { app.terminate() } }
    let gallery = app.buttons["watch-device-00000000-0000-0000-0000-000000000060"]
    try await visible(gallery, timeout: 45)
    try await enabled(gallery, timeout: 90)
    attach(app, "watch-large-text-devices")
    gallery.tap()
    try await label(app.staticTexts["watch-exhibition-state"], equals: "Exhibiting")
    attach(app, "watch-large-text-status")
    let stop = app.buttons["watch-stop"]
    reach(stop, in: app)
    try await enabled(stop)
    stop.tap()
    try await visible(app.tables.buttons["Stop exhibition"].firstMatch)
    try await visible(app.tables.staticTexts["Stop exhibition on Gallery iPad?"])
    attach(app, "watch-large-text-confirmation")
    app.buttons["AX_ActionContentControllerCancelButton"].firstMatch.tap()
  }

  @MainActor func testPhoneDisconnectionDisablesExhibitionControls() async throws {
    guard ProcessInfo.processInfo.environment["PLINTH_WATCH_DISCONNECT_TEST"] == "1" else {
      throw XCTSkip("Run with an isolated paired Simulator and its connection driver")
    }
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en"]
    app.launch()
    addTeardownBlock { MainActor.assumeIsolated { app.terminate() } }
    let gallery = app.buttons["watch-device-00000000-0000-0000-0000-000000000060"]
    try await visible(gallery, timeout: 45)
    try await enabled(gallery, timeout: 90)
    gallery.tap()
    try await label(app.staticTexts["watch-exhibition-state"], equals: "Exhibiting")
    attach(app, "watch-disconnect-ready")
    let driverToken = try XCTUnwrap(
      ProcessInfo.processInfo.environment["PLINTH_WATCH_DRIVER_TOKEN"])
    let phoneOff = FileManager.default.temporaryDirectory.appendingPathComponent(
      "plinth-watch-driver-\(driverToken)")
    let disconnected = expectation(
      for: NSPredicate { _, _ in FileManager.default.fileExists(atPath: phoneOff.path) },
      evaluatedWith: nil)
    await fulfillment(of: [disconnected], timeout: 90)
    app.buttons["watch-refresh"].firstMatch.tap()
    let stop = app.buttons["watch-stop"]
    reach(stop, in: app)
    let warning = app.descendants(matching: .any).matching(identifier: "watch-warning").firstMatch
    let unavailable = expectation(
      for: NSPredicate(format: "exists == true AND label == %@", "iPhone unavailable"),
      evaluatedWith: warning)
    await fulfillment(of: [unavailable], timeout: 90)
    reach(stop, in: app)
    try await visible(stop)
    XCTAssertFalse(stop.isEnabled)
    attach(app, "watch-disconnected-disabled-controls")
    reach(warning, in: app)
    attach(app, "watch-phone-disconnected")
  }

  @MainActor func testEnglishStatusAndVoiceOver() async throws {
    try await localizedStatus("en", status: "Exhibiting")
  }
  @MainActor func testJapaneseStatusAndVoiceOver() async throws {
    try await localizedStatus("ja", status: "展示中")
  }
  @MainActor func testKoreanStatusAndVoiceOver() async throws {
    try await localizedStatus("ko", status: "전시 중")
  }
  @MainActor func testChineseStatusAndVoiceOver() async throws {
    try await localizedStatus("zh-Hans", status: "展示中")
  }

  @MainActor func testPairedPhoneStatusAndExhibitionControls() async throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launch()
    addTeardownBlock { app.terminate() }
    let gallery = app.buttons["watch-device-00000000-0000-0000-0000-000000000060"]
    let lobby = app.buttons["watch-device-00000000-0000-0000-0000-000000000061"]
    try await visible(gallery, timeout: 45)
    try await enabled(gallery, timeout: 90)
    try await visible(lobby)
    attach(app, "watch-approved-devices")
    gallery.tap()
    try await label(app.staticTexts["watch-selected-name"], equals: "Gallery iPad")
    try await label(app.staticTexts["watch-exhibition-state"], equals: "Exhibiting")
    attach(app, "watch-gallery-status")
    let stop = app.buttons["watch-stop"]
    reach(stop, in: app)
    try await enabled(stop)
    stop.tap()
    try await visible(app.tables.buttons["Stop exhibition"].firstMatch)
    try await visible(app.tables.staticTexts["Stop exhibition on Gallery iPad?"])
    attach(app, "watch-stop-confirmation")
    app.buttons["AX_ActionContentControllerCancelButton"].firstMatch.tap()
    try await enabled(stop)
    stop.tap()
    app.tables.buttons["Stop exhibition"].firstMatch.tap()
    app.swipeDown()
    try await label(app.staticTexts["watch-exhibition-state"], equals: "Exhibition paused")
    attach(app, "watch-gallery-paused")
    let resume = app.buttons["watch-resume"]
    reach(resume, in: app)
    try await enabled(resume)
    resume.tap()
    app.swipeDown()
    try await label(app.staticTexts["watch-exhibition-state"], equals: "Exhibiting")
    let restart = app.buttons["watch-restart"]
    reach(restart, in: app)
    try await enabled(restart)
    restart.tap()
    try await visible(app.tables.buttons["Restart exhibition"].firstMatch)
    app.tables.buttons["Restart exhibition"].firstMatch.tap()
    reach(app.staticTexts["watch-command-progress"], in: app)
    try await label(app.staticTexts["watch-command-progress"], equals: "Exhibition restarted")
    attach(app, "watch-gallery-restarted")
    app.buttons["watch-back"].firstMatch.tap()
    try await visible(lobby)
    lobby.tap()
    try await label(app.staticTexts["watch-selected-name"], equals: "Lobby Mac")
    try await label(app.staticTexts["watch-exhibition-state"], equals: "Exhibiting")
    attach(app, "watch-lobby-status")
  }

  @MainActor private static func setTextSize(_ size: CGFloat, slider: XCUIElement) {
    for _ in 0..<12 where abs(slider.normalizedSliderPosition - size) > 0.01 {
      let decreasing = slider.normalizedSliderPosition > size
      slider.coordinate(withNormalizedOffset: .init(dx: decreasing ? 0.12 : 0.88, dy: 0.5)).tap()
    }
  }

  @MainActor private func visible(_ element: XCUIElement, timeout: TimeInterval = 15) async throws {
    let ready = expectation(for: NSPredicate(format: "exists == true"), evaluatedWith: element)
    await fulfillment(of: [ready], timeout: timeout)
    guard element.exists else { throw WaitFailure.timedOut }
  }

  @MainActor private func localizedStatus(_ language: String, status: String) async throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", language]
    app.launch()
    addTeardownBlock { MainActor.assumeIsolated { app.terminate() } }
    let gallery = app.buttons["watch-device-00000000-0000-0000-0000-000000000060"]
    try await visible(gallery, timeout: 45)
    try await enabled(gallery, timeout: 90)
    gallery.tap()
    try await label(app.staticTexts["watch-exhibition-state"], equals: status)
    attach(app, "watch-status-\(language)")
    if #available(watchOS 27.0, *) {
      let voiceOver = XCUIDevice.shared.voiceOverService
      defer { try? voiceOver.disable() }
      try voiceOver.enable()
      var speech: [String] = []
      for _ in 0..<24 {
        speech.append(try voiceOver.moveForward().utterance)
        if speech.contains(where: { $0.contains("Gallery") })
          && speech.contains(where: { $0.contains(status) })
        {
          break
        }
      }
      XCTAssertTrue(speech.contains { $0.contains("Gallery") }, speech.joined(separator: " | "))
      XCTAssertTrue(speech.contains { $0.contains(status) }, speech.joined(separator: " | "))
      try voiceOver.disable()
    }
  }

  @MainActor private func reach(_ element: XCUIElement, in app: XCUIApplication) {
    for _ in 0..<5 where !element.exists || !element.isHittable { app.swipeUp() }
  }
  @MainActor private func enabled(_ element: XCUIElement, timeout: TimeInterval = 20) async throws {
    let ready = expectation(
      for: NSPredicate(format: "exists == true AND enabled == true"), evaluatedWith: element)
    await fulfillment(of: [ready], timeout: timeout)
    guard element.exists && element.isEnabled else { throw WaitFailure.timedOut }
  }
  @MainActor private func label(_ element: XCUIElement, equals value: String) async throws {
    let ready = expectation(
      for: NSPredicate(format: "exists == true AND label == %@", value), evaluatedWith: element)
    await fulfillment(of: [ready], timeout: 25)
    guard element.exists && element.label == value else { throw WaitFailure.timedOut }
  }
  @MainActor private func attach(_ app: XCUIApplication, _ name: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
