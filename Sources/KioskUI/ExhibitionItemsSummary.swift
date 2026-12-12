import KioskCore
import KioskLocalization
import KioskPresentation
import SwiftUI

struct ExhibitionItemsSummary: View {
  let items: [ExhibitionItem]
  @Environment(\.locale) private var locale

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
        VStack(alignment: .leading, spacing: 4) {
          HStack {
            Text(verbatim: String(index + 1)).monospacedDigit().foregroundStyle(.secondary)
            Text(L10n.string(Presenters.exhibitionKindKey(item.kind), locale: locale)).font(
              .headline)
          }
          Text(verbatim: String(item.content.prefix(200))).lineLimit(3)
          switch item.advance {
          case .stay:
            Text(L10n.string("Keep displaying", locale: locale)).font(.caption).foregroundStyle(
              .secondary)
          case .after(let seconds):
            LabeledContent(L10n.string("Display seconds", locale: locale), value: String(seconds))
              .font(.caption).foregroundStyle(.secondary)
          case .videoEnd(let maximum):
            Text(L10n.string("At playback end", locale: locale)).font(.caption).foregroundStyle(
              .secondary)
            if let maximum {
              LabeledContent(L10n.string("Maximum seconds", locale: locale), value: String(maximum))
                .font(.caption).foregroundStyle(.secondary)
            }
          }
        }
        .accessibilityElement(children: .combine)
      }
    }
  }
}
