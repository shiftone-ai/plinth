import Foundation
import UIKit
import XCTest
import XCUIAutomation

extension MobileWorkflowUITests {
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
    search.typeText("Set This URL in Plinth")
    dismissKeyboardTutorial(shortcuts)
    let action = shortcuts.cells["Set This URL in Plinth"].firstMatch
    try await exists(action, timeout: 25)
    action.tap()
    attach(shortcuts, "url-shortcuts-action")
    let addURL = shortcuts.buttons["Add New Item"].firstMatch
    if !addURL.exists { shortcuts.buttons["URL"].firstMatch.tap() }
    try await exists(addURL)
    addURL.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).tap()
    attach(shortcuts, "url-shortcuts-parameter")
    let input = shortcuts.textFields.firstMatch
    try await exists(input)
    input.tap()
    let candidate = "https://example.com/shortcut?fixture=1#part"
    try await typeShortcutURL(candidate, in: input, shortcuts: shortcuts)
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
    attach(shortcuts, "shortcuts-result")
  }

  @MainActor private func newShortcutSearch(_ shortcuts: XCUIApplication) async throws
    -> XCUIElement
  {
    shortcuts.activate()
    dismissShortcutResult(shortcuts)
    dismissKeyboardTutorial(shortcuts)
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
    _ candidate: String, in input: XCUIElement, shortcuts: XCUIApplication
  ) async throws {
    try await exists(shortcuts.keyboards.firstMatch)
    var entered = ""
    for character in candidate {
      let key = shortcuts.keys[String(character)].firstMatch
      if key.exists && key.isHittable {
        key.tap()
      } else {
        input.typeText(String(character))
      }
      entered.append(character)
      let reflected = expectation(
        for: NSPredicate(format: "value == %@", entered), evaluatedWith: input)
      await fulfillment(of: [reflected], timeout: 3)
    }
    input.typeText("\n")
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
