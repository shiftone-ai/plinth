import AppIntents
import KioskCore
import KioskMobileApp
import UIKit

struct SetURLIntent: AppIntent {
  static let title = LocalizedStringResource("Set This URL in Plinth", table: "AppIntents")

  @Parameter(
    title: LocalizedStringResource("URL", table: "AppIntents"),
    inputConnectionBehavior: .connectToPreviousIntentResult)
  var urls: [URL]?

  @available(iOS 26.0, *)
  static var supportedModes: IntentModes { .foreground(.immediate) }

  @available(iOS, deprecated: 26.0)
  static var openAppWhenRun: Bool { true }

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    guard let application = UIApplication.shared.delegate as? MobileApplication else {
      throw SetURLError.unavailable
    }
    switch application.receiveSharedURL((urls ?? []).map(\.absoluteString)) {
    case .accepted:
      return .result(
        dialog: IntentDialog(
          LocalizedStringResource("Review the URL in Plinth", table: "AppIntents")))
    case .rejected(let failure): throw SetURLError.input(failure)
    case .unavailable: throw SetURLError.unavailable
    }
  }
}

private enum SetURLError: LocalizedError {
  case input(SharedURLInputFailure)
  case unavailable

  var errorDescription: String? {
    let resource: LocalizedStringResource
    switch self {
    case .input(.missingURL):
      resource = LocalizedStringResource("No URL was provided", table: "AppIntents")
    case .input(.multipleURLs):
      resource = LocalizedStringResource("Provide one URL at a time", table: "AppIntents")
    case .input(.tooLong):
      resource = LocalizedStringResource("The URL is too long", table: "AppIntents")
    case .input:
      resource = LocalizedStringResource("Provide an HTTP or HTTPS URL", table: "AppIntents")
    case .unavailable:
      resource = LocalizedStringResource("Cannot receive a URL now", table: "AppIntents")
    }
    return String(localized: resource)
  }
}
