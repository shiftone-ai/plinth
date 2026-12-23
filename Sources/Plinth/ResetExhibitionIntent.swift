import AppIntents
import AppKit
import KioskMacApp

struct ResetExhibitionIntent: AppIntent {
  static let title = LocalizedStringResource("Reset Exhibition", table: "AppIntents")

  @available(macOS 26.0, *)
  static var supportedModes: IntentModes { .foreground(.immediate) }

  @available(macOS, deprecated: 26.0)
  static var openAppWhenRun: Bool { true }

  @MainActor
  func perform() async throws -> some IntentResult {
    guard let application = NSApplication.shared.delegate as? MacApplication,
      application.resetExhibitionFromShortcut()
    else { throw ResetExhibitionError.unavailable }
    return .result()
  }
}

private enum ResetExhibitionError: LocalizedError {
  case unavailable

  var errorDescription: String? {
    String(localized: LocalizedStringResource("Cannot reset exhibition now", table: "AppIntents"))
  }
}
