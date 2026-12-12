import Foundation
import UIKit
import XCTest
import XCUIAutomation

extension MobileWorkflowUITests {
  @MainActor func testAutomaticAllowlistTracksSequenceURLs() async throws {
    continueAfterFailure = false
    let app = sequenceApplication()
    let url = app.textFields["start-url"]
    try await exists(url)
    try await sequenceReplace(url, text: "https://first.example/home", app: app)
    let initialKind = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH %@", "item-kind-")
    ).firstMatch
    let firstID = String(initialKind.identifier.dropFirst("item-kind-".count))
    let add = app.buttons["add-exhibition-item"]
    sequenceReach(add, app: app)
    add.tap()
    app.buttons["Web page"].tap()
    let secondID = try sequenceNewItemID(excluding: [firstID], app: app)
    let secondURL = app.textFields["item-content-\(secondID)"]
    try await sequenceReplace(secondURL, text: "https://second.example/show", app: app)
    let secondDuration = app.textFields["item-duration-\(secondID)"]
    try await value(secondDuration, equals: "5")
    XCTAssertFalse(app.switches["item-advance-\(secondID)"].exists)
    let firstDuration = app.textFields["item-duration-\(firstID)"]
    sequenceReach(firstDuration, app: app, towardsTop: true)
    try await value(firstDuration, equals: "5")
    XCTAssertFalse(app.switches["item-advance-\(firstID)"].exists)
    let secondOrigin = sequenceAutomaticOrigin("https://second.example", app: app)
    sequenceReach(secondOrigin, app: app)
    try await exists(secondOrigin)
    let automatic = app.descendants(matching: .any).matching(identifier: "automatic-origin")
    XCTAssertEqual(automatic.count, 2)
    attach(app, "automatic-origin-sequence")
    try await sequenceReplace(
      secondURL, text: "https://updated.example/show", app: app, towardsTop: true)
    let updatedOrigin = sequenceAutomaticOrigin("https://updated.example", app: app)
    sequenceReach(updatedOrigin, app: app)
    try await exists(updatedOrigin)
    XCTAssertFalse(secondOrigin.exists)
    XCTAssertEqual(automatic.count, 2)
    attach(app, "automatic-origin-sequence-updated")
  }

  @MainActor func testAdvanceSelectionMatchesDurationEditor() async throws {
    continueAfterFailure = false
    let app = sequenceApplication(language: "ja")
    let advance = app.switches.matching(
      NSPredicate(format: "identifier BEGINSWITH %@", "item-advance-")
    ).firstMatch
    sequenceReach(advance, app: app)
    let id = String(advance.identifier.dropFirst("item-advance-".count))
    let duration = app.textFields["item-duration-\(id)"]
    XCTAssertFalse(duration.exists)
    attach(app, "advance-before-selection")
    try await value(advance, equals: "0")
    advance.switches.firstMatch.tap()
    try await exists(duration)
    attach(app, "advance-duration-selected")
    try await value(advance, equals: "1")
    advance.switches.firstMatch.tap()
    try await value(advance, equals: "0")
    XCTAssertFalse(duration.exists)
    attach(app, "advance-stay-selected")
  }

  @MainActor func testIconDiscardWaitsForConfirmation() async throws {
    guard UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory else {
      throw XCTSkip("Run at an accessibility text size")
    }
    continueAfterFailure = false
    let app = sequenceApplication()
    let url = app.textFields["start-url"]
    sequenceReach(url, app: app)
    try await sequenceReplace(url, text: "https://example.com/unsaved", app: app)
    let discard = app.buttons["Discard changes"]
    let confirm = app.buttons.matching(identifier: "confirm-discard-changes").firstMatch
    discard.tap()
    try await exists(confirm)
    attach(app, "sequence-discard-confirmation")
    XCTAssertEqual(url.value as? String, "https://example.com/unsaved")
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.12)).tap()
    let dismissed = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: confirm)
    await fulfillment(of: [dismissed], timeout: 5)
    XCTAssertEqual(url.value as? String, "https://example.com/unsaved")
    discard.tap()
    try await exists(confirm)
    confirm.tap()
    XCTAssertNotEqual(url.value as? String, "https://example.com/unsaved")
    attach(app, "sequence-discard-confirmed")
  }

  @MainActor func testSeededMediaSequenceDisplaysOnSelectedScreen() async throws {
    let environment = ProcessInfo.processInfo.environment
    guard let service = environment["PLINTH_MEDIA_SERVICE"],
      service.hasPrefix("ai.shiftone.plinth.tests.media."),
      let origin = environment["PLINTH_MEDIA_ORIGIN"]
    else { throw XCTSkip("Requires the isolated media sequence fixture") }
    continueAfterFailure = false
    let external = environment["PLINTH_MEDIA_EXTERNAL"] == "1"
    let app = XCUIApplication()
    app.launchArguments = ["-AppleLanguages", "(en)"]
    app.launchEnvironment["PLINTH_TEST_CREDENTIAL_SERVICE"] = service
    app.launchEnvironment["PLINTH_TEST_ISOLATED_CREDENTIALS"] = "1"
    addTeardownBlock { app.terminate() }
    app.launch()
    let start = app.buttons["start-exhibition"]
    try await exists(app.webViews.staticTexts["Sequence Web"], timeout: 20)
    attach(app, "sequence-native-web")
    let screen = try XCTUnwrap(
      external ? XCUIScreen.screens.dropFirst().first : XCUIScreen.screens.first)
    let imageReady = expectation(
      for: NSPredicate { _, _ in
        MainActor.assumeIsolated {
          guard let pixel = try? self.sequencePixel(screen, x: 0.5) else { return false }
          return pixel[0] > 180 && pixel[1] < 60 && pixel[2] < 60
        }
      }, evaluatedWith: nil)
    await fulfillment(of: [imageReady], timeout: 15)
    sequenceAttachScreen(screen, "sequence-native-image")
    let wait = try XCTUnwrap(URL(string: origin + "/__wait?path=/hls/segment-00.ts"))
    let (_, response) = try await URLSession.shared.data(from: wait)
    XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
    let videoReady = expectation(
      for: NSPredicate { _, _ in
        MainActor.assumeIsolated {
          guard let left = try? self.sequencePixel(screen, x: 0.35),
            let right = try? self.sequencePixel(screen, x: 0.65),
            let top = try? self.sequencePixel(screen, x: 0.5, y: 0.35),
            let bottom = try? self.sequencePixel(screen, x: 0.5, y: 0.65)
          else { return false }
          return zip(left.prefix(3), right.prefix(3)).contains { abs(Int($0) - Int($1)) > 50 }
            || zip(top.prefix(3), bottom.prefix(3)).contains { abs(Int($0) - Int($1)) > 50 }
        }
      }, evaluatedWith: nil)
    await fulfillment(of: [videoReady], timeout: 10)
    sequenceAttachScreen(screen, "sequence-native-hls-after-video-end")
    try await exists(app.webViews.staticTexts["Sequence HTML"], timeout: 20)
    sequenceAttachScreen(screen, "sequence-native-html")
    app.buttons["request-unlock"].tap()
    try await exists(app.secureTextFields["unlock-passcode"])
    app.secureTextFields["unlock-passcode"].tap()
    app.secureTextFields["unlock-passcode"].typeText("plinth-sequence-passcode")
    app.buttons["verify-passcode"].tap()
    try await exists(start)
    XCTAssertFalse(app.webViews.firstMatch.exists)
    sequenceAttachScreen(screen, "sequence-native-stopped-after-unlock")
  }

  @MainActor private func sequenceAttachScreen(_ screen: XCUIScreen, _ name: String) {
    let attachment = XCTAttachment(screenshot: screen.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  @MainActor private func sequencePixel(_ screen: XCUIScreen, x: Double, y: Double = 0.5) throws
    -> [UInt8]
  {
    let image = try XCTUnwrap(screen.screenshot().image.cgImage)
    let pixel = try XCTUnwrap(
      image.cropping(
        to: CGRect(
          x: Double(image.width) * x, y: Double(image.height) * y, width: 1, height: 1)))
    var rgba = [UInt8](repeating: 0, count: 4)
    try rgba.withUnsafeMutableBytes { bytes in
      let context = try XCTUnwrap(
        CGContext(
          data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
          space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    }
    return rgba
  }

  @MainActor func testHTMLInputRetainsRapidTyping() async throws {
    continueAfterFailure = false
    let app = sequenceApplication()
    let kind = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH %@", "item-kind-")
    ).firstMatch
    try await exists(kind)
    kind.tap()
    app.buttons["HTML document"].tap()
    let html = app.textViews.firstMatch
    try await exists(html)
    html.tap()
    html.typeText("<p>Typing survives</p>")
    let geometry = XCTAttachment(
      string:
        "Input: \(html.frame)\nForm: \(app.collectionViews.firstMatch.frame)\nKeyboard: \(app.keyboards.firstMatch.frame)"
    )
    geometry.name = "sequence-input-geometry"
    geometry.lifetime = .keepAlways
    add(geometry)
    let visible = expectation(
      for: NSPredicate { _, _ in
        MainActor.assumeIsolated {
          let form = app.collectionViews.firstMatch.frame
          let bottom =
            app.keyboards.firstMatch.exists ? app.keyboards.firstMatch.frame.minY : form.maxY
          return html.frame.minY >= form.minY && html.frame.maxY <= min(form.maxY, bottom)
        }
      }, evaluatedWith: nil)
    await fulfillment(of: [visible], timeout: 5)
    attach(app, "sequence-rapid-html-input")
    try await value(html, equals: "<p>Typing survives</p>")
  }

  @MainActor func testSequenceEditorValidatesReordersAndPersistsHTML() async throws {
    continueAfterFailure = false
    let app = sequenceApplication()
    let url = app.textFields["start-url"]
    try await exists(url)
    url.tap()
    url.typeText("https://example.com/home\n")
    let setup = app.secureTextFields["setup-passcode"]
    sequenceReach(setup, app: app)
    setup.tap()
    setup.typeText("plinth-sequence-passcode\n")
    let savePasscode = app.buttons["save-passcode"]
    sequenceReach(savePasscode, app: app)
    savePasscode.tap()
    let save = app.buttons["save-profile"]
    try await enabled(save)
    save.tap()
    try await enabled(app.buttons["start-exhibition"])
    sequenceReach(url, app: app, towardsTop: true)
    let initialKind = app.descendants(matching: .any).matching(
      NSPredicate(format: "identifier BEGINSWITH %@", "item-kind-")
    ).firstMatch
    let webID = String(initialKind.identifier.dropFirst("item-kind-".count))
    XCTAssertFalse(webID.isEmpty)
    try await sequenceChooseDuration(webID, app: app)
    let webDuration = app.textFields["item-duration-\(webID)"]
    try await sequenceReplace(webDuration, text: "-1", app: app)
    try await exists(app.staticTexts["Enter a display time greater than zero"])
    XCTAssertFalse(save.isEnabled)
    attach(app, "sequence-invalid-duration")
    try await sequenceReplace(webDuration, text: "2.5", app: app)

    let add = app.buttons["add-exhibition-item"]
    sequenceReach(add, app: app)
    add.tap()
    let menuState = XCTAttachment(string: app.debugDescription)
    menuState.name = "sequence-add-menu-accessibility"
    menuState.lifetime = .keepAlways
    self.add(menuState)
    attach(app, "sequence-add-item-menu")
    let htmlChoice = app.descendants(matching: .any).matching(
      NSPredicate(format: "label == %@", "HTML document")
    ).firstMatch
    try await exists(htmlChoice, timeout: 5)
    htmlChoice.tap()
    let htmlField = app.textViews.matching(
      NSPredicate(format: "identifier BEGINSWITH %@", "item-content-")
    ).firstMatch
    sequenceReach(htmlField, app: app)
    let htmlID = String(htmlField.identifier.dropFirst("item-content-".count))
    htmlField.tap()
    htmlField.typeText("<p id='native'>SequenceNativeReady</p>")
    try await value(htmlField, equals: "<p id='native'>SequenceNativeReady</p>")
    try await sequenceChooseDuration(htmlID, app: app)
    try await sequenceReplace(app.textFields["item-duration-\(htmlID)"], text: "120", app: app)
    attach(app, "sequence-html-editor")
    let move = app.buttons["move-item-up-\(htmlID)"]
    sequenceReach(move, app: app, towardsTop: true)
    move.tap()
    sequenceReach(add, app: app)
    add.tap()
    attach(app, "sequence-add-image-menu")
    let imageChoice = app.descendants(matching: .any).matching(
      NSPredicate(format: "label == %@", "Image")
    ).firstMatch
    try await exists(imageChoice, timeout: 5)
    imageChoice.tap()
    let known = Set([webID, htmlID])
    let imageID = try sequenceNewItemID(excluding: known, app: app)
    let remove = app.buttons["remove-item-\(imageID)"]
    sequenceReach(remove, app: app, towardsTop: true)
    remove.tap()
    try await enabled(save)
    save.tap()
    try await enabled(app.buttons["start-exhibition"])
    sequenceReach(app.textViews["item-content-\(htmlID)"], app: app, towardsTop: true)
    attach(app, "sequence-saved-order")

    app.terminate()
    app.launch()
    try await exists(app.webViews.staticTexts["SequenceNativeReady"], timeout: 25)
    attach(app, "sequence-html-after-relaunch")
    app.buttons["request-unlock"].tap()
    let unlock = app.secureTextFields["unlock-passcode"]
    try await exists(unlock)
    unlock.tap()
    unlock.typeText("plinth-sequence-passcode")
    app.buttons["verify-passcode"].tap()
    try await exists(app.buttons["start-exhibition"])
    let restored = app.textViews["item-content-\(htmlID)"]
    sequenceReach(restored, app: app, towardsTop: true)
    XCTAssertEqual(restored.value as? String, "<p id='native'>SequenceNativeReady</p>")
    XCTAssertTrue(app.buttons["move-item-up-\(htmlID)"].exists)
    XCTAssertFalse(app.buttons["move-item-up-\(htmlID)"].isEnabled)
    attach(app, "sequence-administrator-after-unlock")
  }

  @MainActor
  private func sequenceAutomaticOrigin(_ address: String, app: XCUIApplication) -> XCUIElement {
    app.descendants(matching: .any).matching(
      NSPredicate(format: "identifier == %@ AND value == %@", "automatic-origin", address)
    ).firstMatch
  }

  @MainActor
  private func sequenceApplication(language: String = "en") -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-AppleLanguages", "(\(language))"]
    app.launchEnvironment["PLINTH_TEST_CREDENTIAL_SERVICE"] =
      "ai.shiftone.plinth.tests.sequence.\(UUID().uuidString)"
    app.launchEnvironment["PLINTH_TEST_ISOLATED_CREDENTIALS"] = "1"
    addTeardownBlock { app.terminate() }
    app.launch()
    return app
  }

  @MainActor
  private func sequenceChooseDuration(_ id: String, app: XCUIApplication) async throws {
    let advance = app.switches["item-advance-\(id)"]
    if advance.exists {
      sequenceReach(advance, app: app)
      if advance.value as? String == "0" { advance.switches.firstMatch.tap() }
    }
    try await exists(app.textFields["item-duration-\(id)"])
  }

  @MainActor
  private func sequenceReplace(
    _ field: XCUIElement, text: String, app: XCUIApplication, towardsTop: Bool = false
  )
    async throws
  {
    sequenceReach(field, app: app, towardsTop: towardsTop)
    let old = field.value as? String ?? ""
    field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
    field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count))
    field.typeText(text)
    if field.value as? String != text {
      let attachment = XCTAttachment(
        string:
          "Before: \(old)\nAfter: \(String(describing: field.value))\n\(field.debugDescription)")
      attachment.name = "sequence-field-edit"
      attachment.lifetime = .keepAlways
      add(attachment)
      attach(app, "sequence-field-edit-screen")
    }
    try await value(field, equals: text)
    field.typeText("\n")
    let dismissed = expectation(
      for: NSPredicate(format: "exists == false"), evaluatedWith: app.keyboards.firstMatch)
    await fulfillment(of: [dismissed], timeout: 5)
  }

  @MainActor
  private func sequenceNewItemID(excluding known: Set<String>, app: XCUIApplication) throws
    -> String
  {
    for _ in 0..<5 {
      let identifiers = Set(
        app.descendants(matching: .any).matching(
          NSPredicate(format: "identifier BEGINSWITH %@", "item-kind-")
        ).allElementsBoundByIndex.map { String($0.identifier.dropFirst("item-kind-".count)) })
      let added = identifiers.subtracting(known)
      if added.count == 1 { return try XCTUnwrap(added.first) }
      app.collectionViews.firstMatch.swipeUp()
    }
    XCTFail(app.debugDescription)
    throw NSError(domain: "SequenceUI", code: 1)
  }

  @MainActor
  private func sequenceReach(_ element: XCUIElement, app: XCUIApplication, towardsTop: Bool = false)
  {
    let form = app.collectionViews.firstMatch
    for _ in 0..<18 {
      let viewport = form.frame.insetBy(dx: 0, dy: 12)
      if element.exists, element.isHittable, viewport.contains(element.frame) { return }
      let scrollTowardsTop = element.exists ? element.frame.minY < viewport.minY : towardsTop
      let start = form.coordinate(
        withNormalizedOffset: CGVector(dx: 0.02, dy: scrollTowardsTop ? 0.25 : 0.8))
      let end = form.coordinate(
        withNormalizedOffset: CGVector(dx: 0.02, dy: scrollTowardsTop ? 0.8 : 0.25))
      start.press(forDuration: 0.05, thenDragTo: end)
    }
    XCTAssertTrue(element.isHittable, app.debugDescription)
  }
}
