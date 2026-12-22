import AppKit
import KioskLocalization
import SwiftUI

final class DisplayShieldWebManagementView: NSHostingView<DisplayShieldWebManagement> {
  override func isAccessibilityElement() -> Bool {
    rootView.root.props.standbyWebManagementConnection != nil
  }

  override func accessibilityRole() -> NSAccessibility.Role? { .image }

  override func accessibilityLabel() -> String? {
    L10n.string("Web management QR code", locale: rootView.language.locale)
  }

  override func accessibilityValue() -> Any? {
    rootView.root.props.standbyWebManagementConnection?.url
  }

  override func accessibilityChildren() -> [Any]? { nil }
}
