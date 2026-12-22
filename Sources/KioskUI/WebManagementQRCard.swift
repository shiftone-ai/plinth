import KioskLocalization
import KioskPresentation
import SwiftUI

public struct WebManagementQRCard: View {
  let connection: WebManagementConnectionProps
  @Environment(\.locale) private var locale

  public init(connection: WebManagementConnectionProps) {
    self.connection = connection
  }

  public var body: some View {
    VStack(spacing: 10) {
      Text(L10n.string("Web management", locale: locale))
        .font(.subheadline.weight(.semibold))
      WebManagementQRCode(url: connection.url, size: 168)
      Text(connection.url)
        .font(.callout.monospacedDigit())
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
        .accessibilityIdentifier("web-management-url")
    }
    .foregroundStyle(.black)
    .padding(14)
    .background(.white, in: RoundedRectangle(cornerRadius: 14))
    .environment(\.colorScheme, .light)
  }
}
