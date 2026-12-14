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
      L10n.string("Start at login and restart after a crash", locale: locale),
      isOn: Binding(
        get: { props.draft.profile.launchesAtLogin }, set: { send(.edit(.launchesAtLogin($0))) })
    )
    .accessibilityIdentifier("launch-at-login")
    if let status = props.loginItemStatus {
      Group {
        switch status {
        case .enabled: Text(L10n.string("Login item enabled", locale: locale))
        case .requiresApproval:
          Text(L10n.string("Awaiting approval in System Settings", locale: locale))
        case .notRegistered: Text(L10n.string("Login item not registered", locale: locale))
        case .unavailable: Text(L10n.string("Could not access login items", locale: locale))
        }
      }
      .font(.caption).foregroundStyle(.secondary)
    }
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
