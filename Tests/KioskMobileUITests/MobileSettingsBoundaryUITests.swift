import Foundation
import XCTest
import XCUIAutomation

final class MobileSettingsBoundaryUITests: XCTestCase {
  @MainActor func testSettingsRemainAtTopAfterRotationAndScrolling() async throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchEnvironment["PLINTH_TEST_CREDENTIAL_SERVICE"] =
      "ai.shiftone.plinth.tests.settings.rotation.\(UUID().uuidString)"
    app.launchEnvironment["PLINTH_TEST_ISOLATED_CREDENTIALS"] = "1"
    addTeardownBlock {
      await MainActor.run {
        XCUIDevice.shared.orientation = .portrait
        app.terminate()
      }
    }
    app.launch()
    let form = app.collectionViews.firstMatch
    XCTAssertTrue(form.waitForExistence(timeout: 10))
    XCUIDevice.shared.orientation = .landscapeLeft
    for _ in 0..<3 { form.swipeUp() }
    XCUIDevice.shared.orientation = .portrait
    for _ in 0..<8 { form.swipeDown() }
    let destination = app.buttons["exhibition-destination"]
    XCTAssertTrue(destination.isHittable)
    XCTAssertLessThan(destination.frame.midY, app.frame.midY)
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = "settings-after-rotation-and-scroll"
    screenshot.lifetime = .keepAlways
    add(screenshot)
  }

  @MainActor func testCatalogSyncIsUnavailableWithoutCloudKitEntitlement() async throws {
    guard ProcessInfo.processInfo.environment["PLINTH_EXPECT_CLOUD_UNAVAILABLE"] == "1" else {
      throw XCTSkip("Requires a build without the CloudKit entitlement")
    }
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchEnvironment["PLINTH_TEST_CREDENTIAL_SERVICE"] =
      "ai.shiftone.plinth.tests.catalog.no-cloud.\(UUID().uuidString)"
    app.launchEnvironment["PLINTH_TEST_ISOLATED_CREDENTIALS"] = "1"
    addTeardownBlock { await MainActor.run { app.terminate() } }
    app.launch()
    let enable = app.buttons["catalog-sync-enable"]
    for _ in 0..<5 where !enable.exists || !enable.isHittable {
      app.collectionViews.firstMatch.swipeUp()
    }
    XCTAssertTrue(enable.isHittable)
    XCTAssertFalse(enable.isEnabled)
    XCTAssertEqual(app.state, .runningForeground)
  }
}
