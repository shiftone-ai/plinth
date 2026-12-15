import KioskCore
import KioskPresentation
import Testing

struct WebManagementStandbyTests {
  private let builtIn = DisplayDescriptor(id: "internal", name: "Built-in", builtIn: true)
  private let external = DisplayDescriptor(id: "external", name: "External", builtIn: false)
  private let url = "http://192.0.2.10:47623/"

  @Test(arguments: [AppMode.exhibiting, .paused, .safeHold, .administration, .unlocking])
  func standbyQRUsesTheCurrentEnabledManagementURL(mode: AppMode) {
    var state = makeState()
    state.mode = mode
    let expectedURL = [.exhibiting, .paused, .safeHold].contains(mode) ? url : nil
    #expect(Presenters.root(state).standbyWebManagementURL == expectedURL)

    state.webServerURL = nil
    #expect(Presenters.root(state).standbyWebManagementURL == nil)
    state.webServerURL = url
    state.savedProfile?.webAdministrationEnabled = false
    #expect(Presenters.root(state).standbyWebManagementURL == nil)
  }

  @Test(arguments: [AppMode.paused, .safeHold])
  func blackStatusShowsQRWhenThePinnedExhibitionDisplayIsUnavailable(mode: AppMode) {
    var state = makeState()
    state.mode = mode
    #expect(!Presenters.root(state).showsMacStatusOnRemainingDisplay)

    state.macDisplays = [builtIn]
    let fallback = Presenters.root(state)
    #expect(fallback.showsMacStatusOnRemainingDisplay)
    #expect(fallback.standbyWebManagementURL == url)

    state.mode = .unlocking
    #expect(!Presenters.root(state).showsMacStatusOnRemainingDisplay)
  }

  @Test func waitingAtStartupUsesTheSavedDisplayAndExcludesWindowMode() {
    var state = makeState()
    state.activeMacDisplayID = nil
    state.mode = .safeHold
    state.macDisplays = [builtIn]
    #expect(Presenters.root(state).showsMacStatusOnRemainingDisplay)

    state.savedProfile?.macOutput?.mode = .projectionWindow
    #expect(!Presenters.root(state).showsMacStatusOnRemainingDisplay)
  }

  private func makeState() -> RootState {
    var state = RootState()
    state.savedProfile = KioskProfile(
      startURL: "https://example.com", navigation: .init(rules: []),
      macOutput: .init(displayID: external.id), webAdministrationEnabled: true)
    state.webServerRunning = true
    state.webServerURL = url
    state.activeMacDisplayID = external.id
    state.macDisplays = [builtIn, external]
    return state
  }
}
