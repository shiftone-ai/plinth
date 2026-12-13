import Foundation
import KioskCore
import KioskLocalization

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

extension NativeEffectPort {
  func openInformationPage(_ page: InformationPage, locale: String) async {
    let language = L10n.languageCode(for: Locale(identifier: locale))
    var address: String
    switch page {
    case .privacy: address = "https://shiftone-ai.github.io/plinth/\(language)/privacy.html"
    case .support: address = "https://shiftone-ai.github.io/plinth/\(language)/support.html"
    case .cameraAndMicrophoneSettings:
      address = "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera"
    }
    #if DEBUG
      if let testAddress = ProcessInfo.processInfo.environment["PLINTH_TEST_INFORMATION_PAGE_URL"] {
        address = testAddress
      }
    #endif
    guard !Task.isCancelled, let url = URL(string: address) else { return }
    #if os(macOS)
      _ = NSWorkspace.shared.open(url)
    #else
      _ = await UIApplication.shared.open(url)
    #endif
  }
}
