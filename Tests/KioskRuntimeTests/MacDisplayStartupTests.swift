import KioskCore
import KioskRuntime
import Testing

@MainActor
struct MacDisplayStartupTests {
  private let monitor = DisplayDescriptor(id: "A", name: "Projector", builtIn: false)
  private let dummy = DisplayDescriptor(id: "B", name: "Dummy", builtIn: false)
  private let laptop = DisplayDescriptor(id: "C", name: "Built-in", builtIn: true)

  @Test func loginWithAStoredMissingDisplayWaitsForThatDisplayBeforeLoading() throws {
    let fixture = RuntimeFixture()
    defer { fixture.runtime.stop() }
    let runtime = fixture.runtime
    var profile = try fixture.profile()
    profile.macOutput = .init(displayID: monitor.id)
    profile.launchesAtLogin = true
    runtime.send(.macDisplaysChanged([laptop]), from: .platform)
    runtime.send(
      .bootstrapped(profile: profile, credentialsConfigured: true, displayCount: 1),
      from: .root)
    #expect(runtime.snapshot.root.mode == .safeHold)
    try #require(runtime.snapshot.root.macDisplayRecovery == .waitingForDisplay)
    let standby = try #require(runtime.snapshot.root.presentationOperation)
    fixture.port.deliver(.presentationApplied(standby), source: .platform)
    #expect(runtime.snapshot.exhibition.phase == .inactive)

    runtime.send(.macDisplaysChanged([laptop, dummy]), from: .platform)
    #expect(runtime.snapshot.root.macDisplayRecovery == .waitingForDisplay)
    runtime.send(.macDisplaysChanged([laptop, dummy, monitor]), from: .platform)
    let settling = try #require(runtime.snapshot.root.macDisplayRecovery?.operation)
    #expect(fixture.port.effects.map(\.kind).contains(.scheduleDisplayRecovery(deadline: 2)))
    #expect(runtime.snapshot.exhibition.phase == .inactive)

    fixture.clock.advance(by: 2)
    fixture.port.deliver(.displayRecoveryDeadlineReached(settling), source: .idleClock)
    let presentation = try #require(runtime.snapshot.root.presentationOperation)
    #expect(
      fixture.port.effects.contains(
        Effect(presentation, .applyPresentation(.init(displayID: monitor.id)))))
    fixture.port.deliver(.presentationApplied(presentation), source: .platform)
    let create = try #require(runtime.snapshot.exhibition.operation)
    fixture.port.deliver(.surfaceCreated(create), source: .webSurface)
    let load = try #require(runtime.snapshot.exhibition.operation)
    fixture.port.deliver(.webFinished(load), source: .webSurface)
    #expect(runtime.snapshot.root.mode == .exhibiting)
  }

  @Test func unlockCancelsWaitingAndWebResumeCanStartWaitingAgain() throws {
    let fixture = RuntimeFixture()
    defer { fixture.runtime.stop() }
    let runtime = fixture.runtime
    var profile = try fixture.profile()
    profile.macOutput = .init(displayID: monitor.id)
    runtime.send(.macDisplaysChanged([laptop]), from: .platform)
    runtime.send(
      .bootstrapped(profile: profile, credentialsConfigured: true, displayCount: 1),
      from: .root)
    let standby = try #require(runtime.snapshot.root.presentationOperation)
    fixture.port.deliver(.presentationApplied(standby), source: .platform)
    #expect(runtime.snapshot.root.presentationAcquired)
    #expect(runtime.snapshot.root.presentationOperation == nil)
    #expect(runtime.send(.unlockRequested, from: .platform).reply == .accepted)
    #expect(runtime.rootProps.props.showsUnlock)
    #expect(runtime.send(.unlockCancelled, from: .unlock).reply == .accepted)
    #expect(runtime.snapshot.root.macDisplayRecovery == nil)

    #expect(
      runtime.send(.webResumeExhibitionRequested, from: .webAdministration).reply == .accepted)
    let release = try #require(runtime.snapshot.root.presentationOperation)
    #expect(fixture.port.effects.contains(Effect(release, .releasePresentation)))
    fixture.port.deliver(.presentationReleased(release), source: .platform)
    #expect(runtime.snapshot.root.waitingForMacDisplay)
    #expect(runtime.snapshot.exhibition.phase == .inactive)
  }

  @Test func webResumeWhileWaitingUsesTheNewlySavedDisplay() throws {
    let fixture = RuntimeFixture()
    defer { fixture.runtime.stop() }
    let runtime = fixture.runtime
    var profile = try fixture.profile()
    profile.macOutput = .init(displayID: monitor.id)
    runtime.send(.macDisplaysChanged([laptop, dummy]), from: .platform)
    runtime.send(
      .bootstrapped(profile: profile, credentialsConfigured: true, displayCount: 2),
      from: .root)
    let standby = try #require(runtime.snapshot.root.presentationOperation)
    fixture.port.deliver(.presentationApplied(standby), source: .platform)
    try #require(runtime.snapshot.root.waitingForMacDisplay)
    #expect(
      runtime.send(.webResumeExhibitionRequested, from: .webAdministration).reply
        == .rejected(.invalidState))

    #expect(
      runtime.send(.draftEdited(.macDisplayID(dummy.id)), from: .webAdministration).reply
        == .accepted)
    #expect(runtime.send(.saveDraftRequested, from: .webAdministration).reply == .accepted)
    let save = try #require(
      fixture.port.effects.last { effect in
        if case .saveProfile = effect.kind { return true }
        return false
      })
    guard case .saveProfile(let saved) = save.kind else { return }
    fixture.port.deliver(.profileSaved(save.token, saved), source: .profileRepository)
    #expect(runtime.snapshot.root.waitingForMacDisplay)
    #expect(runtime.snapshot.root.canResumeExhibition)
    try #require(
      runtime.send(.webResumeExhibitionRequested, from: .webAdministration).reply == .accepted)
    let release = try #require(runtime.snapshot.root.presentationOperation)
    fixture.port.deliver(.presentationReleased(release), source: .platform)
    #expect(runtime.snapshot.root.mode == .enteringKiosk)
    #expect(runtime.snapshot.root.activeMacDisplayID == dummy.id)
    #expect(
      fixture.port.effects.map(\.kind).contains(.applyPresentation(.init(displayID: dummy.id))))
  }
}
