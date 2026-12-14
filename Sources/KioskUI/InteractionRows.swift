import KioskCore
import KioskLocalization
import SwiftUI

struct InteractionRows: View {
  let interaction: InteractionPolicy
  let send: (ProfileDraftEdit) -> Void
  @Environment(\.locale) private var locale

  var body: some View {
    Toggle(
      L10n.string("Autoplay media with sound", locale: locale),
      isOn: Binding(
        get: { interaction.allowsAudioAutoplay },
        set: { send(.allowsAudioAutoplay($0)) })
    )
    .accessibilityIdentifier("allow-autoplay")
    Toggle(
      L10n.string("Allow scrolling", locale: locale),
      isOn: Binding(
        get: { interaction.allowsScroll },
        set: { send(.allowsScroll($0)) })
    )
    .accessibilityIdentifier("allow-scroll")
    Toggle(
      L10n.string("Allow dragging", locale: locale),
      isOn: Binding(
        get: { interaction.allowsDrag },
        set: { send(.allowsDrag($0)) })
    )
    .accessibilityIdentifier("allow-drag")
  }
}
