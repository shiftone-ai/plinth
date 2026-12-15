import KioskLocalization
import SwiftUI

public struct WebManagementQRCard: View {
  let url: String
  @Environment(\.locale) private var locale

  public init(url: String) {
    self.url = url
  }

  public var body: some View {
    VStack(spacing: 8) {
      Text(L10n.string("Web management", locale: locale))
        .font(.caption.weight(.semibold))
      WebManagementQRCode(url: url, size: 168)
    }
    .foregroundStyle(.black)
    .padding(12)
    .background(.white, in: RoundedRectangle(cornerRadius: 14))
  }
}
