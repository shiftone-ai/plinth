import UIKit
import XCTest
import XCUIAutomation

extension MobileWorkflowUITests {
  @MainActor func testDeviceTrackpadIgnoresMultipleFingersAndAcceptsTheNextSingleTap() async throws
  {
    #if !targetEnvironment(simulator)
      throw XCTSkip("The Simulator fixture supplies Guided Access status for input testing")
    #else
      if #available(iOS 27.0, *) { try XCUIDevice.shared.voiceOverService.disable() }
      let app = try await configuredExternalExhibition(
        path: "/rotation", trackpad: true, simulatedGuidedAccess: true)
      app.buttons["start-exhibition"].tap()
      try await exists(app.webViews.staticTexts["Waiting"])
      let controls = app.otherElements["external-control"]
      try await exists(controls)
      moveTrackpadCursor(
        controls, over: app.webViews.firstMatch, by: CGVector(dx: -0.3, dy: -0.3))
      app.scrollViews["external-scroll-input"].twoFingerTap()
      XCTAssertTrue(app.webViews.staticTexts["Waiting"].exists)
      XCTAssertFalse(app.webViews.staticTexts["Corner activated"].exists)
      controls.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.9)).tap()
      try await exists(app.webViews.staticTexts["Corner activated"])
      attach(app, "trackpad-after-multiple-fingers")
    #endif
  }

  @MainActor func testDeviceTrackpadDirectTouchAndAdministratorEntryWithVoiceOver() async throws {
    #if !targetEnvironment(simulator)
      throw XCTSkip("The Simulator fixture supplies Guided Access status for input testing")
    #else
      guard #available(iOS 27.0, *) else { throw XCTSkip("Requires VoiceOver test support") }
      let voiceOver = XCUIDevice.shared.voiceOverService
      try voiceOver.disable()
      let app = try await configuredExternalExhibition(
        path: "/rotation", trackpad: true, simulatedGuidedAccess: true, language: "en")
      app.buttons["start-exhibition"].tap()
      try await exists(app.webViews.staticTexts["Waiting"])
      let controls = app.otherElements["external-control"]
      try await exists(controls)
      try voiceOver.enable()
      defer { try? voiceOver.disable() }
      app.activate()
      var foundControls = false
      var speech: [String] = []
      for _ in 0..<80 {
        let utterance = try voiceOver.moveForward().utterance
        speech.append(utterance)
        if utterance.contains("External display controls") {
          foundControls = true
          break
        }
      }
      XCTAssertTrue(foundControls, speech.joined(separator: " | "))
      moveTrackpadCursor(
        controls, over: app.webViews.firstMatch, by: CGVector(dx: -0.3, dy: -0.3))
      controls.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.9)).tap()
      try await exists(app.webViews.staticTexts["Corner activated"])
      XCTAssertTrue(voiceOver.isEnabled)
      XCTAssertEqual(app.buttons["request-unlock"].label, "Administrator unlock")
      app.buttons["request-unlock"].doubleTap()
      try await exists(app.secureTextFields["unlock-passcode"])
      XCTAssertFalse(app.webViews.firstMatch.exists)
      attach(app, "trackpad-voiceover-administrator")
    #endif
  }
}
