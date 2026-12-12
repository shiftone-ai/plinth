import Foundation
import UIKit
import XCTest
import XCUIAutomation

extension MobileWorkflowUITests {
  @MainActor func testTimeAutomationResetsExhibition() async throws {
    guard ProcessInfo.processInfo.environment["PLINTH_TIME_AUTOMATION_TEST"] == "1" else {
      throw XCTSkip("Run explicitly on an isolated Simulator")
    }
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchEnvironment["PLINTH_TEST_CREDENTIAL_SERVICE"] =
      "ai.shiftone.plinth.tests.timed-shortcut.\(UUID().uuidString)"
    app.launchEnvironment["PLINTH_TEST_ISOLATED_CREDENTIALS"] = "1"
    app.launch()
    addTeardownBlock { app.terminate() }
    try await configureStoreReviewDemo(app)
    for _ in 0..<3 { app.collectionViews.firstMatch.swipeDown() }
    let idle = app.textFields["idle-seconds"]
    reach(idle, app: app)
    idle.tap()
    let old = idle.value as? String ?? ""
    idle.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + "900")
    try await value(idle, equals: "900")
    idle.typeText("\n")
    app.buttons["save-profile"].tap()
    try await enabled(app.buttons["start-exhibition"])
    app.buttons["start-exhibition"].tap()
    try await exists(app.webViews.links["NEXT EXHIBIT"], timeout: 30)
    let shortcuts = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
    shortcuts.activate()
    for _ in 0..<6 {
      let automation = shortcuts.buttons["Automation"].firstMatch
      if automation.exists && automation.isHittable {
        automation.tap()
        break
      }
      let back = shortcuts.buttons["BackButton"].firstMatch
      guard back.exists && back.isHittable else { break }
      back.tap()
    }
    try await exists(shortcuts.staticTexts["No Automations"])
    shortcuts.buttons["New Automation"].tap()
    let timeOfDay = shortcuts.staticTexts["Time of Day"].firstMatch
    try await exists(timeOfDay)
    timeOfDay.tap()
    let fireDate = Date().addingTimeInterval(240)
    let time = Calendar.current.dateComponents([.hour, .minute], from: fireDate)
    let hour = try XCTUnwrap(time.hour)
    let minute = try XCTUnwrap(time.minute)
    shortcuts.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: String(hour))
    shortcuts.pickerWheels.element(boundBy: 1).adjust(
      toPickerWheelValue: String(format: "%02d", minute))
    shortcuts.staticTexts["Run Immediately"].firstMatch.tap()
    attach(shortcuts, "time-automation-trigger")
    shortcuts.buttons["Next"].tap()
    let create = shortcuts.buttons["Create New Shortcut"]
    try await exists(create)
    create.tap()
    let search = shortcuts.searchFields.firstMatch
    try await exists(search)
    search.tap()
    search.typeText("Reset Exhibition")
    let action = shortcuts.cells["Reset Exhibition"].firstMatch
    try await exists(action, timeout: 25)
    action.tap()
    attach(shortcuts, "time-automation-action")
    let done = shortcuts.buttons["Done"].firstMatch
    try await exists(done)
    done.tap()
    addTeardownBlock {
      MainActor.assumeIsolated { Self.removeTestAutomation(shortcuts) }
    }
    app.activate()
    let next = app.webViews.links["NEXT EXHIBIT"]
    try await exists(next, timeout: 30)
    next.tap()
    try await exists(app.webViews.links["FIRST EXHIBIT"], timeout: 20)
    XCTAssertGreaterThan(fireDate.timeIntervalSinceNow, 20)
    attach(app, "time-automation-armed-away-from-start")
    let reset = expectation(for: NSPredicate(format: "exists == true"), evaluatedWith: next)
    await fulfillment(of: [reset], timeout: max(1, fireDate.timeIntervalSinceNow + 90))
    _ = try XCTUnwrap(next.exists ? next : nil, "The timed automation did not reset the exhibition")
    XCTAssertGreaterThan(Date().timeIntervalSince(fireDate), -60)
    let screen = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    screen.name = "time-automation-fired"
    screen.lifetime = .keepAlways
    add(screen)
    XCTAssertFalse(app.webViews.links["FIRST EXHIBIT"].exists)
    attach(app, "time-automation-reset-to-start")
  }

  @MainActor private static func removeTestAutomation(_ shortcuts: XCUIApplication) {
    shortcuts.activate()
    let automation = shortcuts.tabBars.buttons["Automation"]
    for _ in 0..<6 where !automation.isHittable {
      let back = shortcuts.buttons["BackButton"].firstMatch
      if back.exists && back.isHittable { back.tap() } else { break }
    }
    if automation.exists && automation.isHittable { automation.tap() }
    if !shortcuts.staticTexts["No Automations"].exists {
      let row = shortcuts.cells.firstMatch
      if row.exists {
        row.swipeLeft()
        let delete = shortcuts.buttons["Delete"].firstMatch
        if delete.waitForExistence(timeout: 5) { delete.tap() }
      }
    }
    XCTAssertTrue(shortcuts.staticTexts["No Automations"].waitForExistence(timeout: 10))
  }

  @MainActor func testSharedURLShortcutReceivesItsInput() async throws {
    guard ProcessInfo.processInfo.environment["PLINTH_SHORTCUTS_TEST"] == "1" else {
      throw XCTSkip("Run explicitly on an isolated Simulator")
    }
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchEnvironment["PLINTH_TEST_CREDENTIAL_SERVICE"] =
      "ai.shiftone.plinth.tests.shortcuts-url.\(UUID().uuidString)"
    app.launchEnvironment["PLINTH_TEST_ISOLATED_CREDENTIALS"] = "1"
    app.launch()
    addTeardownBlock { app.terminate() }
    let pending = app.buttons["shared-url-cancel"]
    if pending.waitForExistence(timeout: 3) { pending.tap() }
    let shortcuts = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
    let search = try await newShortcutSearch(shortcuts)
    search.tap()
    if shortcuts.buttons["Clear text"].exists { shortcuts.buttons["Clear text"].tap() }
    search.typeText("URL")
    dismissKeyboardTutorial(shortcuts)
    let source = shortcuts.cells["URL"].firstMatch
    try await exists(source, timeout: 25)
    source.tap()
    // The system URL action exposes its parameter only after entering edit mode.
    shortcuts.coordinate(withNormalizedOffset: .init(dx: 0.25, dy: 0.17)).tap()
    let candidate = "https://example.com/shortcut?fixture=1#part"
    try await typeShortcutURL(candidate, shortcuts: shortcuts)
    let nextAction = shortcuts.searchFields.firstMatch
    try await exists(nextAction)
    nextAction.tap()
    if shortcuts.buttons["Clear text"].exists { shortcuts.buttons["Clear text"].tap() }
    nextAction.typeText("Set This URL in Plinth")
    let action = shortcuts.cells["Set This URL in Plinth"].firstMatch
    try await exists(action, timeout: 25)
    action.tap()
    attach(shortcuts, "url-shortcuts-configured")
    let run = shortcuts.buttons["play"]
    try await exists(run)
    run.tap()
    let screen = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    screen.name = "url-shortcuts-after-run"
    screen.lifetime = .keepAlways
    add(screen)
    try await finishShortcutRun(shortcuts)
    app.activate()
    try await exists(app.staticTexts["shared-url-value"], timeout: 20)
    XCTAssertEqual(app.staticTexts["shared-url-value"].label, candidate)
    attach(app, "url-shortcuts-received")
    app.buttons["shared-url-cancel"].tap()
  }

  @MainActor func testResetExhibitionFromShortcuts() async throws {
    let scenario = ProcessInfo.processInfo.environment["PLINTH_SHORTCUTS_TEST"]
    guard ["1", "physical"].contains(scenario) else {
      throw XCTSkip("Run explicitly on an isolated Simulator or test device")
    }
    continueAfterFailure = false
    let shortcuts = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    shortcuts.activate()
    if shortcuts.buttons["Continue"].exists { shortcuts.buttons["Continue"].tap() }
    dismissShortcutResult(shortcuts)
    let app = XCUIApplication()
    app.launchEnvironment["PLINTH_TEST_CREDENTIAL_SERVICE"] =
      "ai.shiftone.plinth.tests.shortcuts.\(UUID().uuidString)"
    app.launchEnvironment["PLINTH_TEST_ISOLATED_CREDENTIALS"] = "1"
    app.launch()
    try await configureStoreReviewDemo(app)
    app.buttons["start-exhibition"].tap()
    let next = app.webViews.links["NEXT EXHIBIT"]
    try await exists(next, timeout: 30)
    next.tap()
    try await exists(app.webViews.links["FIRST EXHIBIT"], timeout: 20)
    attach(app, "shortcuts-before")
    if scenario == "physical" {
      shortcuts.activate()
      let resetCell = shortcuts.cells.matching(
        NSPredicate(format: "label BEGINSWITH %@", "展示をリセット")
      ).firstMatch
      let all = shortcuts.buttons.matching(
        NSPredicate(format: "label == %@", "すべてのショートカット")
      ).firstMatch
      for _ in 0..<3 {
        if resetCell.exists { break }
        if all.exists {
          all.tap()
        } else if shortcuts.buttons["BackButton"].exists {
          shortcuts.buttons["BackButton"].tap()
        }
      }
      // Shortcuts owns the cell label; its run button has a stable system identifier.
      let reset = resetCell.buttons.matching(identifier: "shortcut.button.run").firstMatch
      try await exists(reset)
      reset.tap()
      attach(shortcuts, "physical-shortcut-result")
    } else {
      try await runResetShortcut(shortcuts, springboard: springboard)
    }
    app.activate()
    try await exists(app.webViews.links["NEXT EXHIBIT"], timeout: 30)
    XCTAssertFalse(app.webViews.links["FIRST EXHIBIT"].exists)
    attach(app, "shortcuts-after")
  }

  @MainActor private func runResetShortcut(
    _ shortcuts: XCUIApplication, springboard: XCUIApplication
  ) async throws {
    let search = try await newShortcutSearch(shortcuts)
    search.tap()
    if shortcuts.buttons["Clear text"].exists { shortcuts.buttons["Clear text"].tap() }
    search.typeText("Reset Exhibition")
    if UIDevice.current.userInterfaceIdiom == .pad { search.typeText("\n") }
    let tutorial = springboard.buttons["Continue"]
    if tutorial.exists { tutorial.tap() }
    let action = shortcuts.cells["Reset Exhibition"].firstMatch
    try await exists(action, timeout: 25)
    action.tap()
    if UIDevice.current.userInterfaceIdiom == .pad {
      let run = shortcuts.buttons["Run Shortcut"]
      try await enabled(run)
      run.tap()
    } else {
      let run = shortcuts.buttons["play"]
      try await exists(run)
      attach(shortcuts, "shortcuts-ready-to-run")
      run.tap()
    }
    try await finishShortcutRun(shortcuts)
    let result = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    result.name = "shortcuts-result"
    result.lifetime = .keepAlways
    add(result)
  }

  @MainActor private func newShortcutSearch(_ shortcuts: XCUIApplication) async throws
    -> XCUIElement
  {
    shortcuts.activate()
    dismissShortcutResult(shortcuts)
    dismissKeyboardTutorial(shortcuts)
    let library = shortcuts.tabBars.buttons["Library"]
    if library.exists && library.isHittable { library.tap() }
    if shortcuts.buttons["Continue"].exists { shortcuts.buttons["Continue"].tap() }
    let existingSearch = shortcuts.searchFields.firstMatch
    let cancelSearch = shortcuts.buttons["Cancel"].firstMatch
    if existingSearch.exists && cancelSearch.exists && cancelSearch.isHittable {
      cancelSearch.tap()
    }
    let create = shortcuts.buttons.matching(
      NSPredicate(
        format: "identifier == %@ OR label == %@ OR label == %@", "main.button.newshortcut",
        "New Shortcut", "Create Shortcut")
    ).firstMatch
    for _ in 0..<6 where !create.exists {
      if library.exists && library.isHittable {
        library.tap()
        continue
      }
      let all = shortcuts.descendants(matching: .any).matching(identifier: "All Shortcuts")
        .firstMatch
      if all.exists && all.isHittable {
        all.tap()
        continue
      }
      let back = shortcuts.buttons["BackButton"]
      guard back.exists else { break }
      back.tap()
    }
    try await exists(create)
    create.tap()
    let initialTree = XCTAttachment(string: shortcuts.debugDescription)
    initialTree.name = "shortcuts-new-controls"
    initialTree.lifetime = .keepAlways
    add(initialTree)
    attach(shortcuts, "shortcuts-new")
    let editor = shortcuts.buttons["Editor"]
    if editor.exists { editor.tap() }
    let search = shortcuts.searchFields.firstMatch
    let ready = expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: search)
    await fulfillment(of: [ready], timeout: 20)
    let tree = XCTAttachment(string: shortcuts.debugDescription)
    tree.name = "shortcuts-editor-controls"
    tree.lifetime = .keepAlways
    add(tree)
    return search
  }

  @MainActor private func dismissShortcutResult(_ shortcuts: XCUIApplication) {
    for app in [shortcuts, XCUIApplication(bundleIdentifier: "com.apple.springboard")] {
      let done = app.buttons["Done"].firstMatch
      if done.exists && done.isHittable { done.tap() }
      let cancel = app.buttons["Cancel"].firstMatch
      if !app.searchFields.firstMatch.exists && cancel.exists && cancel.isHittable { cancel.tap() }
    }
  }

  @MainActor private func dismissKeyboardTutorial(_ shortcuts: XCUIApplication) {
    for app in [shortcuts, XCUIApplication(bundleIdentifier: "com.apple.springboard")] {
      let tutorial = app.buttons["Continue"].firstMatch
      if tutorial.exists && tutorial.isHittable { tutorial.tap() }
    }
  }

  @MainActor private func typeShortcutURL(
    _ candidate: String, shortcuts: XCUIApplication
  ) async throws {
    try await exists(shortcuts.keyboards.firstMatch)
    var layout = 0
    for character in candidate {
      var key = shortcuts.keys[String(character)].firstMatch
      if !key.exists || !key.isHittable {
        let wanted = character.isLetter ? 0 : ("=#".contains(character) ? 2 : 1)
        if layout == 0 || wanted == 0 {
          shortcuts.coordinate(withNormalizedOffset: .init(dx: 0.06, dy: 0.89)).tap()
          layout = layout == 0 ? 1 : 0
        }
        if layout != wanted {
          shortcuts.coordinate(withNormalizedOffset: .init(dx: 0.06, dy: 0.82)).tap()
          layout = wanted
        }
        key = shortcuts.keys[String(character)].firstMatch
      }
      try await exists(key)
      key.tap()
    }
    shortcuts.coordinate(withNormalizedOffset: .init(dx: 0.88, dy: 0.89)).tap()
  }

  @MainActor private func finishShortcutRun(_ shortcuts: XCUIApplication) async throws {
    let shortDone = shortcuts.buttons["Done"].firstMatch
    let systemDone = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Done"]
      .firstMatch
    let completed = expectation(
      for: NSPredicate { _, _ in
        MainActor.assumeIsolated {
          (shortDone.exists && shortDone.isHittable) || (systemDone.exists && systemDone.isHittable)
        }
      }, evaluatedWith: nil)
    await fulfillment(of: [completed], timeout: 30)
    if shortDone.exists && shortDone.isHittable { shortDone.tap() } else { systemDone.tap() }
  }

}
