import AppKit
import KioskLocalization
import SwiftUI

final class DisplayShieldWebManagementView: NSHostingView<DisplayShieldWebManagement> {
  override func isAccessibilityElement() -> Bool { false }

  override func accessibilityRole() -> NSAccessibility.Role? { .group }

  override func accessibilityLabel() -> String? {
    L10n.string("Web management", locale: rootView.language.locale)
  }

  override func accessibilityChildren() -> [Any]? {
    guard let connection = rootView.root.props.standbyWebManagementConnection else { return [] }
    let locale = rootView.language.locale
    return [
      makeElement(
        role: .image, identifier: "web-management-qr",
        label: L10n.string("Web management QR code", locale: locale),
        value: connection.url),
      makeElement(
        role: .staticText, identifier: "web-management-ip-address",
        label: L10n.string("IP address", locale: locale),
        value: connection.ipAddress),
      makeElement(
        role: .staticText, identifier: "web-management-port",
        label: L10n.string("Port", locale: locale),
        value: String(connection.port)),
      makeElement(
        role: .staticText, identifier: "web-management-url",
        label: nil,
        value: connection.url),
    ]
  }

  private func makeElement(
    role: NSAccessibility.Role, identifier: String, label: String?, value: String
  ) -> NSAccessibilityElement {
    let element = NSAccessibilityElement()
    element.setAccessibilityParent(self)
    element.setAccessibilityRole(role)
    element.setAccessibilityIdentifier(identifier)
    if let label { element.setAccessibilityLabel(label) }
    element.setAccessibilityValue(value)
    element.setAccessibilityFrameInParentSpace(bounds)
    return element
  }
}
