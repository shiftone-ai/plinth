import KioskCore
import KioskLocalization
import SwiftUI

struct RemoteMacDeviceSettingsRows: View {
  let profile: KioskProfile
  let send: (ProfileDraftEdit) -> Void
  @Environment(\.locale) private var locale

  var body: some View {
    Toggle(
      L10n.string("Start at login and restart after a crash", locale: locale),
      isOn: Binding(get: { profile.launchesAtLogin }, set: { send(.launchesAtLogin($0)) }))
    Toggle(
      L10n.string("Return to the exhibition when another app comes to the front", locale: locale),
      isOn: Binding(get: { profile.returnsToFront }, set: { send(.returnsToFront($0)) }))
    Toggle(
      L10n.string("Allow camera and microphone", locale: locale),
      isOn: Binding(
        get: { profile.allowsCameraAndMicrophone }, set: { send(.allowsCameraAndMicrophone($0)) }))
    if profile.allowsCameraAndMicrophone {
      Label(
        L10n.string("Works after macOS on the exhibition Mac allows access", locale: locale),
        systemImage: "info.circle"
      )
      .font(.caption).foregroundStyle(.secondary)
    }
  }
}
