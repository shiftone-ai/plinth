import KioskLocalization
import KioskPresentation
import KioskRuntimeSupport
import KioskUI
import SwiftUI

struct DisplayShieldWebManagement: View {
  let root: RenderPropsStore<RootProps>
  let language: LanguagePreference

  var body: some View {
    if let connection = root.props.standbyWebManagementConnection {
      WebManagementQRCard(connection: connection)
        .environment(\.locale, language.locale)
    }
  }
}
