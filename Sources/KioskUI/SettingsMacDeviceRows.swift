import KioskCore
import KioskLocalization
import KioskPresentation
import SwiftUI

struct SettingsMacDeviceRows: View {
  let props: SettingsProps
  let send: (SettingsIntent) -> Void
  @Environment(\.locale) private var locale

  var body: some View {
    Toggle(
      L10n.string("Return to the exhibition when another app comes to the front", locale: locale),
      isOn: Binding(
        get: { props.draft.profile.returnsToFront }, set: { send(.edit(.returnsToFront($0))) })
    )
    .accessibilityIdentifier("return-to-front")
    Toggle(
      L10n.string("Allow camera and microphone", locale: locale),
      isOn: Binding(
        get: { props.draft.profile.allowsCameraAndMicrophone },
        set: { send(.edit(.allowsCameraAndMicrophone($0))) })
    )
    .accessibilityIdentifier("allow-camera-microphone")
    switch props.cameraAndMicrophoneStatus {
    case .waiting:
      Label(
        L10n.string("Answer the macOS access request", locale: locale), systemImage: "hourglass"
      )
      .font(.caption).foregroundStyle(.secondary)
    case .allowed:
      Label(L10n.string("Allowed in macOS", locale: locale), systemImage: "checkmark.circle")
        .font(.caption).foregroundStyle(.secondary)
    case .denied:
      Label(
        L10n.string("Blocked in macOS", locale: locale), systemImage: "exclamationmark.triangle"
      )
      .foregroundStyle(.red)
      .accessibilityIdentifier("camera-microphone-blocked")
      Button(L10n.string("Open Privacy & Security", locale: locale)) {
        send(.openInformationPage(.cameraAndMicrophoneSettings, locale: locale.identifier))
      }
    case nil: EmptyView()
    }
  }
}
