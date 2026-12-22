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
      ViewThatFits(in: .horizontal) {
        address.fixedSize(horizontal: true, vertical: false)
        address.frame(maxWidth: 280, alignment: .leading)
      }
    }
    .foregroundStyle(.black)
    .padding(14)
    .background(.white, in: RoundedRectangle(cornerRadius: 14))
    .environment(\.colorScheme, .light)
  }

  private var address: some View {
    VStack(alignment: .leading, spacing: 4) {
      WebManagementAddressView(connection: connection)
    }
    .font(.callout)
    .monospacedDigit()
  }
}
