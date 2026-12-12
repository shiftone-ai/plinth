import KioskLocalization
import KioskPresentation
import SwiftUI

struct AutomaticOriginView: View {
  let origin: AutomaticOriginProps
  @Environment(\.locale) private var locale

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Label(origin.address, systemImage: "lock.fill")
      Text(L10n.string("Automatically added", locale: locale))
        .font(.caption)
        .foregroundStyle(.secondary)
      Text(scope).font(.caption).foregroundStyle(.secondary)
    }
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityElement(children: .combine)
    .accessibilityLabel(L10n.string("Automatically allowed exhibition destination", locale: locale))
    .accessibilityValue(origin.address)
    .accessibilityHint(scope)
    .accessibilityIdentifier("automatic-origin")
  }

  private var scope: String {
    String(
      format: L10n.string("Allowed while displaying items %@", locale: locale),
      origin.itemNumbers.map(String.init).joined(separator: ", "))
  }
}
