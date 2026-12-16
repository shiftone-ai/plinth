import KioskLocalization
import KioskPresentation
import SwiftUI

struct SettingsManagementSections: View {
  let settings: SettingsProps
  let remote: RemoteManagementProps
  let send: (SettingsIntent) -> Void
  @Environment(\.locale) private var locale

  var body: some View {
    #if os(macOS)
      Section(L10n.string("Ways to manage this Mac", locale: locale)) {
        SettingsWebManagementRows(
          title: L10n.string("Web browser", locale: locale), props: settings, send: send)
        SettingsRemoteManagementRows(
          title: L10n.string("Another Plinth app", locale: locale), props: remote, send: send)
      }
    #else
      Section(L10n.string("Web management", locale: locale)) {
        SettingsWebManagementRows(
          title: L10n.string("Allow web management", locale: locale), props: settings, send: send)
      }
      Section(L10n.string("Remote management", locale: locale)) {
        SettingsRemoteManagementRows(
          title: L10n.string("Allow remote management", locale: locale), props: remote, send: send)
      }
    #endif
  }
}
