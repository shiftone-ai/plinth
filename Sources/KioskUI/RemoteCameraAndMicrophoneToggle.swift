import KioskLocalization
import SwiftUI

struct RemoteCameraAndMicrophoneToggle: View {
  let allowed: Bool
  let send: (Bool) -> Void
  @Environment(\.locale) private var locale

  var body: some View {
    Toggle(
      L10n.string("Allow camera and microphone", locale: locale),
      isOn: Binding(get: { allowed }, set: { send($0) }))
    if allowed {
      Label(
        L10n.string("Works after macOS on the exhibition Mac allows access", locale: locale),
        systemImage: "info.circle"
      )
      .font(.caption).foregroundStyle(.secondary)
    }
  }
}
