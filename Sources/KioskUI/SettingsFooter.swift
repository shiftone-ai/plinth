import KioskLocalization
import KioskPresentation
import SwiftUI

struct SettingsFooter: View {
  let props: SettingsProps
  let send: (SettingsIntent) -> Void
  @Environment(\.locale) private var locale
  @State private var confirmsDiscard = false

  var body: some View {
    HStack {
      #if os(macOS)
        Button(L10n.string("Quit", locale: locale)) { send(.quit) }
      #endif
      Spacer()
      if props.saveFailed {
        Label(
          L10n.string("Could not save settings", locale: locale),
          systemImage: "exclamationmark.circle"
        )
        .foregroundStyle(.red)
      }
      if props.saving { ProgressView().controlSize(.small) }
      ViewThatFits(in: .horizontal) {
        actions(confirmDiscard: false).labelStyle(.titleOnly).fixedSize(
          horizontal: true, vertical: false)
        actions(confirmDiscard: true).labelStyle(.iconOnly)
      }
    }
    .padding()
    .confirmationDialog(
      L10n.string("Discard changes", locale: locale), isPresented: $confirmsDiscard,
      titleVisibility: .visible
    ) {
      Button(L10n.string("Discard changes", locale: locale), role: .destructive) { send(.discard) }
        .accessibilityIdentifier("confirm-discard-changes")
      Button(L10n.string("Cancel", locale: locale), role: .cancel) {}
    }
  }

  private func actions(confirmDiscard: Bool) -> some View {
    HStack {
      Button(L10n.string("Discard changes", locale: locale), systemImage: "arrow.uturn.backward") {
        if confirmDiscard { confirmsDiscard = true } else { send(.discard) }
      }.disabled(props.saving)
      Button(L10n.string("Save settings", locale: locale), systemImage: "checkmark") {
        send(.save)
      }.disabled(!props.canSave)
        .accessibilityIdentifier("save-profile")
      Button(L10n.string("Start exhibition", locale: locale), systemImage: "play.fill") {
        send(.start)
      }.disabled(!props.canStart)
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier("start-exhibition")
    }
    #if os(iOS)
      .buttonStyle(.bordered)
      .controlSize(.large)
    #endif
  }
}
