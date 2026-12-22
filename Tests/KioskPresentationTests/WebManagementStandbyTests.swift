import KioskCore
import KioskPresentation
import Testing

struct WebManagementStandbyTests {
  private let builtIn = DisplayDescriptor(id: "internal", name: "Built-in", builtIn: true)
  private let external = DisplayDescriptor(id: "external", name: "External", builtIn: false)
  private let url = "http://192.0.2.10:47623/"

  @Test(arguments: [AppMode.exhibiting, .paused, .safeHold, .administration, .unlocking])
  func standbyQRUsesTheCurrentEnabledManagementConnection(mode: AppMode) {
    var state = makeState()
    state.mode = mode
    let expected =
      [.exhibiting, .paused, .safeHold].contains(mode)
      ? Presenters.settings(state, AdministrationState()).webManagementConnection
      : nil
    let standby = Presenters.root(state).standbyWebManagementConnection
    #expect(standby == expected)
    if let standby {
      #expect(standby.url == url)
      #expect(standby.ipAddress == "192.0.2.10")
      #expect(standby.port == 47623)
    }

    state.webServerURL = nil
    #expect(Presenters.root(state).standbyWebManagementConnection == nil)
    state.webServerURL = url
    state.savedProfile?.webAdministrationEnabled = false
    #expect(Presenters.root(state).standbyWebManagementConnection == nil)
  }

  @Test func settingsAndStandbyUseTheAdvertisedIPv6AddressAndListenerPort() {
    var state = makeState()
    state.mode = .safeHold
    let advertisedURL = "http://[2001:db8::10]:47624/"
    state.webServerURL = advertisedURL

    let settingsConnection = Presenters.settings(state, AdministrationState())
      .webManagementConnection
    let standbyConnection = Presenters.root(state).standbyWebManagementConnection

    #expect(standbyConnection == settingsConnection)
    #expect(settingsConnection?.url == advertisedURL)
    #expect(settingsConnection?.ipAddress == "2001:db8::10")
    #expect(settingsConnection?.port == 47624)
  }

  @Test(arguments: [AppMode.paused, .safeHold])
  func blackStatusShowsQRWhenThePinnedExhibitionDisplayIsUnavailable(mode: AppMode) {
    var state = makeState()
    state.mode = mode
    #expect(!Presenters.root(state).showsMacStatusOnRemainingDisplay)

    state.macDisplays = [builtIn]
    let fallback = Presenters.root(state)
    #expect(fallback.showsMacStatusOnRemainingDisplay)
    #expect(fallback.standbyWebManagementConnection?.url == url)
    #expect(fallback.standbyWebManagementConnection?.ipAddress == "192.0.2.10")
    #expect(fallback.standbyWebManagementConnection?.port == 47623)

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
