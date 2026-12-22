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
    let frames = elementFrames(in: bounds)
    return [
      makeElement(
        role: .image, identifier: "web-management-qr",
        label: L10n.string("Web management QR code", locale: locale),
        value: connection.url, frame: frames.qrCode),
      makeElement(
        role: .staticText, identifier: "web-management-ip-address",
        label: L10n.string("IP address", locale: locale),
        value: connection.ipAddress, frame: frames.ipAddress),
      makeElement(
        role: .staticText, identifier: "web-management-port",
        label: L10n.string("Port", locale: locale),
        value: String(connection.port), frame: frames.port),
      makeElement(
        role: .staticText, identifier: "web-management-url",
        label: nil,
        value: connection.url, frame: frames.url),
    ]
  }

  private struct ElementFrames {
    let qrCode: NSRect
    let ipAddress: NSRect
    let port: NSRect
    let url: NSRect
  }

  private func elementFrames(in rect: NSRect) -> ElementFrames {
    guard rect.width > 0, rect.height > 0 else {
      return ElementFrames(qrCode: .zero, ipAddress: .zero, port: .zero, url: .zero)
    }
    let padding: CGFloat = min(14, rect.width / 8, rect.height / 8)
    let contentWidth = max(0, rect.width - padding * 2)
    let contentHeight = max(0, rect.height - padding * 2)
    let titleAllowance = min(26, contentHeight * 0.12)
    let addressHeight = min(64, max(0, (contentHeight - titleAllowance) * 0.3))
    let rowGap: CGFloat = min(4, addressHeight / 8)
    let rowHeight = max(0, (addressHeight - rowGap * 2) / 3)

    let urlFrame = NSRect(x: padding, y: padding, width: contentWidth, height: rowHeight)
    let portFrame = NSRect(
      x: padding, y: urlFrame.maxY + rowGap, width: contentWidth, height: rowHeight)
    let ipFrame = NSRect(
      x: padding, y: portFrame.maxY + rowGap, width: contentWidth, height: rowHeight)

    let qrGap: CGFloat = min(10, max(0, contentHeight - titleAllowance - addressHeight) * 0.1)
    let qrAvailableHeight = max(0, rect.maxY - padding - titleAllowance - (ipFrame.maxY + qrGap))
    let qrSide = min(168, contentWidth, qrAvailableHeight)
    let qrFrame = NSRect(
      x: rect.midX - qrSide / 2, y: ipFrame.maxY + qrGap, width: qrSide, height: qrSide)

    return ElementFrames(qrCode: qrFrame, ipAddress: ipFrame, port: portFrame, url: urlFrame)
  }

  private func makeElement(
    role: NSAccessibility.Role, identifier: String, label: String?, value: String, frame: NSRect
  ) -> NSAccessibilityElement {
    let element = NSAccessibilityElement()
    element.setAccessibilityParent(self)
    element.setAccessibilityRole(role)
    element.setAccessibilityIdentifier(identifier)
    if let label { element.setAccessibilityLabel(label) }
    element.setAccessibilityValue(value)
    element.setAccessibilityFrameInParentSpace(frame)
    return element
  }
}
