import KioskCore
import KioskLocalization
import KioskPresentation
import SwiftUI

struct SettingsWebManagementRows: View {
  let title: String
  let props: SettingsProps
  let send: (SettingsIntent) -> Void
  @Environment(\.locale) private var locale

  var body: some View {
    Group {
      Toggle(
        title,
        isOn: Binding(
          get: { props.draft.profile.webAdministrationEnabled },
          set: { send(.edit(.webAdministrationEnabled($0))) }
        )
      )
      .accessibilityIdentifier("web-management-enabled")
      .disabled(!props.credentialsConfigured)
      #if os(macOS)
        .accessibilityLabel(L10n.string("Allow management from a web browser", locale: locale))
      #endif
      if props.draft.profile.webAdministrationEnabled {
        Label(
          L10n.string("Use a separate network. Web management uses HTTP.", locale: locale),
          systemImage: "exclamationmark.shield"
        )
        .font(.caption).foregroundStyle(.secondary)
        if let connection = props.webManagementConnection {
          connectionDetails(connection)
        }
        if let failure = props.webServerFailure {
          Label(
            failure == .portInUse
              ? L10n.string("Web management port is in use", locale: locale)
              : L10n.string("Web management is unavailable", locale: locale),
            systemImage: "exclamationmark.triangle"
          )
          .foregroundStyle(.red)
          .accessibilityIdentifier("web-management-error")
        }
      }
    }
  }

  @ViewBuilder
  private func connectionDetails(_ connection: WebManagementConnectionProps) -> some View {
    #if os(macOS)
      ViewThatFits(in: .horizontal) {
        HStack {
          VStack(alignment: .leading, spacing: 8) {
            address(connection)
          }
          .fixedSize(horizontal: true, vertical: false)
          Spacer(minLength: 12)
          WebManagementQRCode(url: connection.url, size: 120)
        }
        VStack(alignment: .leading, spacing: 8) {
          address(connection)
          WebManagementQRCode(url: connection.url, size: 120)
        }
      }
    #else
      address(connection)
      WebManagementQRCode(url: connection.url)
    #endif
  }

  @ViewBuilder
  private func address(_ connection: WebManagementConnectionProps) -> some View {
    connectionValue(
      L10n.string("IP address", locale: locale), value: connection.ipAddress,
      identifier: "web-management-ip-address")
    connectionValue(
      L10n.string("Port", locale: locale), value: String(connection.port),
      identifier: "web-management-port")
    Text(connection.url).textSelection(.enabled).accessibilityIdentifier("web-management-url")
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
