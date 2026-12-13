import KioskCore
import Testing

struct ForegroundRecoveryTests {
  @Test(
    arguments: [AppMode.exhibiting, .enteringKiosk],
    [MacOutputSettings.Mode.fixedFullscreen, .projectionWindow])
  func macExhibitionReturnsToTheFrontInsteadOfStopping(
    mode: AppMode, output: MacOutputSettings.Mode
  ) throws {
    var state = try macExhibition()
    state.mode = mode
    state.activeProfile?.macOutput = .init(mode: output)
    let left = try step(state, .applicationDeactivated, id: 7)
    #expect(left.state.mode == mode)
    #expect(left.effects == [Effect(.init(owner: .root, operationID: 7), .reactivateApplication)])
    #expect(left.childControls.isEmpty)
    #expect(left.state.exhibitionStopReason == nil)
  }

  @Test(arguments: [(true, false, true), (false, true, false)])
  func theRunningExhibitionSettingDecidesWhetherPlinthReturnsToTheFront(
    running: Bool, saved: Bool, returns: Bool
  ) throws {
    var state = try macExhibition()
    state.activeProfile?.returnsToFront = running
    state.savedProfile = state.activeProfile
    state.savedProfile?.returnsToFront = saved
    let left = try step(state, .applicationDeactivated, id: 7)
    #expect(left.state.mode == (returns ? .exhibiting : .safeHold))
    #expect(left.effects.contains { $0.kind == .reactivateApplication } == returns)
    #expect(left.state.foregroundResume == (returns ? .none : .awaitingShortcut))
    #expect(left.state.exhibitionStopReason == nil)
  }

  @Test func losingTheForegroundRepeatedlyStopsWithTheReason() throws {
    var state = try macExhibition()
    let interval = ForegroundRecovery.window / Double(ForegroundRecovery.lossLimit)
    for loss in 1..<ForegroundRecovery.lossLimit {
      state = try step(
        state, .applicationDeactivated, id: UInt64(loss), now: Double(loss) * interval
      ).state
      #expect(state.mode == .exhibiting)
    }
    let stopped = try step(
      state, .applicationDeactivated, id: 99,
      now: Double(ForegroundRecovery.lossLimit) * interval)
    #expect(stopped.state.mode == .safeHold)
    #expect(stopped.state.exhibitionStopReason == .foregroundRepeatedlyLost)
    #expect(stopped.state.foregroundResume == .awaitingShortcut)
    #expect(stopped.childControls.contains(.init(.exhibition, .stopExhibition)))
    #expect(!stopped.effects.contains { $0.kind == .reactivateApplication })
  }

  @Test func lossesFartherApartThanTheWindowKeepTheExhibitionRunning() throws {
    var state = try macExhibition()
    for loss in 1...(ForegroundRecovery.lossLimit * 2) {
      let result = try step(
        state, .applicationDeactivated, id: UInt64(loss),
        now: Double(loss) * ForegroundRecovery.window)
      #expect(result.state.mode == .exhibiting)
      state = result.state
    }
  }

  @Test func resumingFromTheShortcutForgetsEarlierLosses() throws {
    var state = try macExhibition()
    for loss in 1...ForegroundRecovery.lossLimit {
      state = try step(state, .applicationDeactivated, id: UInt64(loss)).state
    }
    try #require(state.mode == .safeHold)
    state = try step(state, .shortcutResetRequested, id: 100).state
    state = try step(state, .exhibitionStopped, source: .exhibition, id: 101).state
    try #require(state.mode == .enteringKiosk)
    let left = try step(state, .applicationDeactivated, id: 102)
    #expect(left.state.mode == .enteringKiosk)
    #expect(left.state.exhibitionStopReason == nil)
  }

  @Test func mobileExhibitionStillWaitsForTheUserToReturn() throws {
    var state = try macExhibition()
    state.macDisplays = nil
    state.mobileDisplays = .init(deviceAvailable: true, externalAvailable: false)
    let left = try step(state, .applicationDeactivated, id: 1)
    #expect(left.state.mode == .safeHold)
    #expect(left.state.foregroundResume == .awaitingActivation)
    #expect(!left.effects.contains { $0.kind == .reactivateApplication })
  }

  private func macExhibition() throws -> RootState {
    var state = RootState()
    state.activeProfile = try fixtureProfile()
    state.credentialsConfigured = true
    state.mode = .exhibiting
    state.presentationAcquired = true
    state.macDisplays = [DisplayDescriptor(id: "display-1", name: "Main", builtIn: true)]
    return state
  }

  private func step(
    _ state: RootState, _ event: Event, source: NodeID = .platform, id: UInt64, now: Double = 0
  ) throws -> Transition<RootState> {
    try #require(
      handled(RootMediator.reduce(state, envelope(event, source: source, id: id, now: now))))
  }
}
