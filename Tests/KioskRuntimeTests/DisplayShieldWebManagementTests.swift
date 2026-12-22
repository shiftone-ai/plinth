import KioskCore
import KioskLocalization
import KioskPresentation
import KioskRuntimeSupport
import Testing

@testable import KioskMacApp

@MainActor
struct DisplayShieldWebManagementTests {
  @Test func accessibilityValueMatchesStandbyConnectionURL() {
    var state = RootState()
    state.mode = .safeHold
    state.savedProfile = KioskProfile(
      startURL: "https://example.com", navigation: .init(rules: []),
      webAdministrationEnabled: true)
    state.webServerRunning = true
    state.webServerURL = "http://192.0.2.10:47623/"

    let store = RenderPropsStore(Presenters.root(state))
    let language = LanguagePreference(storageNamespace: "Plinth.Tests.\(state.epoch)")
    let view = DisplayShieldWebManagementView(
      rootView: DisplayShieldWebManagement(root: store, language: language))

    #expect(view.isAccessibilityElement())
    #expect(view.accessibilityValue() as? String == "http://192.0.2.10:47623/")

    state.webServerURL = nil
    store.apply(Presenters.root(state))
    #expect(!view.isAccessibilityElement())
    #expect(view.accessibilityValue() == nil)
  }
}
