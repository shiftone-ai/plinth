import KioskLocalization
import KioskPresentation
import SwiftUI

struct WebManagementAddressView: View {
  let connection: WebManagementConnectionProps
  @Environment(\.locale) private var locale

  var body: some View {
    connectionValue(
      L10n.string("IP address", locale: locale), value: connection.ipAddress,
      identifier: "web-management-ip-address")
    connectionValue(
      L10n.string("Port", locale: locale), value: String(connection.port),
      identifier: "web-management-port")
    Text(connection.url)
      .textSelection(.enabled)
      .accessibilityIdentifier("web-management-url")
  }

  private func connectionValue(_ label: String, value: String, identifier: String) -> some View {
    LabeledContent(label) {
      Text(value).textSelection(.enabled)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(label)
    .accessibilityValue(value)
    .accessibilityIdentifier(identifier)
  }
}
