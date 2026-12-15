import KioskLocalization
import KioskPresentation
import KioskRuntimeSupport
import KioskUI
import SwiftUI

struct DisplayShieldWebManagement: View {
  let root: RenderPropsStore<RootProps>
  let language: LanguagePreference

  var body: some View {
    if let url = root.props.standbyWebManagementURL {
      WebManagementQRCard(url: url)
        .environment(\.locale, language.locale)
    }
  }
}
