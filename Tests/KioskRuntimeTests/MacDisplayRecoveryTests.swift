import KioskCore
import KioskRuntime
import Testing

@MainActor
struct MacDisplayRecoveryTests {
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

  @Test func anotherDisplayCanLeaveAndReturnWithoutReloadingTheExhibition() throws {
    let fixture = RuntimeFixture()
    defer { fixture.runtime.stop() }
    let runtime = fixture.runtime
    runtime.send(.macDisplaysChanged([laptop, monitor, dummy]), from: .platform)
    try fixture.startExhibiting()
    let before = runtime.snapshot.exhibition
    runtime.send(.macDisplaysChanged([laptop, monitor]), from: .platform)
    runtime.send(.macDisplaysChanged([dummy, laptop, monitor]), from: .platform)
    #expect(runtime.snapshot.root.mode == .exhibiting)
    #expect(runtime.snapshot.exhibition == before)
    #expect(fixture.port.effects.last?.kind == .refreshMacPresentation)
  }

  @Test(arguments: [false, true])
  func reconnectWaitsForStableOutputAndSurfaceRelease(releaseFirst: Bool) throws {
    let fixture = RuntimeFixture()
    defer { fixture.runtime.stop() }
    let runtime = fixture.runtime
    runtime.send(.macDisplaysChanged([laptop, monitor, dummy]), from: .platform)
    try fixture.startExhibiting()
    runtime.send(.macDisplaysChanged([laptop, dummy]), from: .platform)
    let release = try #require(runtime.snapshot.exhibition.releaseOperation)
    if releaseFirst { fixture.port.deliver(.surfaceReleased(release), source: .webSurface) }
    fixture.clock.advance(by: 43_200)
    runtime.send(.macDisplaysChanged([dummy, laptop]), from: .platform)
    #expect(runtime.snapshot.root.mode == .safeHold)
    runtime.send(.macDisplaysChanged([dummy, laptop, monitor]), from: .platform)
    #expect(runtime.snapshot.root.mode == .safeHold)
    #expect(runtime.snapshot.root.idleSleepPolicy == .preventSystem)
    let first = try #require(runtime.snapshot.root.macDisplayRecovery?.operation)
    fixture.clock.advance(by: 1)
    runtime.send(.macDisplaysChanged([dummy, monitor]), from: .platform)
    let latest = try #require(runtime.snapshot.root.macDisplayRecovery?.operation)
    #expect(fixture.port.effects.map(\.kind).contains(.cancelOperation(first)))
    #expect(fixture.port.effects.map(\.kind).contains(.scheduleDisplayRecovery(deadline: 43_203)))
    fixture.clock.advance(by: 1)
    fixture.port.deliver(.displayRecoveryDeadlineReached(first), source: .idleClock)
    #expect(runtime.snapshot.root.mode == .safeHold)
    fixture.clock.advance(by: 1)
    fixture.port.deliver(.displayRecoveryDeadlineReached(latest), source: .idleClock)
    if !releaseFirst {
      #expect(runtime.snapshot.root.mode == .safeHold)
      fixture.port.deliver(.surfaceReleased(release), source: .webSurface)
    }
    let token = try #require(runtime.snapshot.root.presentationOperation)
    #expect(
      fixture.port.effects.contains(Effect(token, .applyPresentation(.init(displayID: monitor.id))))
    )
    #expect(runtime.snapshot.root.idleSleepPolicy == .preventSystemAndDisplay)
    fixture.port.deliver(.presentationApplied(token), source: .platform)
    let create = try #require(runtime.snapshot.exhibition.operation)
    fixture.port.deliver(.surfaceCreated(create), source: .webSurface)
    let load = try #require(runtime.snapshot.exhibition.operation)
    fixture.port.deliver(.webFinished(load), source: .webSurface)
    #expect(runtime.snapshot.root.mode == .exhibiting)
  }

  @Test(arguments: [Event.unlockRequested, .systemWillSleep])
  func administratorAndSystemSleepCancelPendingRecovery(interruption: Event) throws {
    let fixture = RuntimeFixture()
    defer { fixture.runtime.stop() }
    let runtime = fixture.runtime
    runtime.send(.macDisplaysChanged([monitor]), from: .platform)
    try fixture.startExhibiting()
    runtime.send(.macDisplaysChanged([]), from: .platform)
    runtime.send(.macDisplaysChanged([monitor]), from: .platform)
    let timer = try #require(runtime.snapshot.root.macDisplayRecovery?.operation)
    runtime.send(interruption, from: .platform)
    fixture.clock.advance(by: 2)
    fixture.port.deliver(.displayRecoveryDeadlineReached(timer), source: .idleClock)
    #expect(
      runtime.snapshot.root.mode == (interruption == .unlockRequested ? .unlocking : .safeHold))
    #expect(runtime.snapshot.root.macDisplayRecovery == nil)
    #expect(runtime.snapshot.root.idleSleepPolicy == .unrestricted)
    #expect(fixture.port.effects.map(\.kind).contains(.cancelOperation(timer)))
  }

  @Test func reconnectDoesNotOverrideAnExplicitStop() throws {
    let fixture = RuntimeFixture()
    defer { fixture.runtime.stop() }
    let runtime = fixture.runtime
    runtime.send(.macDisplaysChanged([monitor]), from: .platform)
    try fixture.startExhibiting()
    runtime.send(.webStopExhibitionRequested, from: .webAdministration)
    let release = try #require(runtime.snapshot.exhibition.releaseOperation)
    fixture.port.deliver(.surfaceReleased(release), source: .webSurface)
    try #require(runtime.snapshot.root.mode == .paused)
    runtime.send(.macDisplaysChanged([]), from: .platform)
    runtime.send(.macDisplaysChanged([monitor]), from: .platform)
    #expect(runtime.snapshot.root.mode == .paused)
    #expect(runtime.snapshot.root.macDisplayRecovery == nil)
  }

  @Test func deactivationAfterDisconnectRequestsForegroundForUnlock() throws {
    let fixture = RuntimeFixture()
    defer { fixture.runtime.stop() }
    let runtime = fixture.runtime
    runtime.send(.macDisplaysChanged([laptop, monitor]), from: .platform)
    try fixture.startExhibiting()
    runtime.send(.macDisplaysChanged([laptop]), from: .platform)
    let beforeDeactivation = fixture.port.effects.count

    runtime.send(.applicationDeactivated, from: .platform)

    #expect(runtime.snapshot.root.mode == .safeHold)
    #expect(
      fixture.port.effects.dropFirst(beforeDeactivation).map(\.kind) == [.reactivateApplication])
  }

  @Test(arguments: [false, true])
  func disconnectKeepsAnOpenUnlock(cancel: Bool) throws {
    let fixture = RuntimeFixture()
    defer { fixture.runtime.stop() }
    let runtime = fixture.runtime
    runtime.send(.macDisplaysChanged([laptop, monitor]), from: .platform)
    try fixture.startExhibiting()
    try #require(runtime.send(.unlockRequested, from: .platform).reply == .accepted)
    let unlockID = try #require(runtime.snapshot.root.unlockID)
    let beforeDisconnect = fixture.port.effects.count
    runtime.send(.macDisplaysChanged([laptop]), from: .platform)
    try #require(runtime.rootProps.props.showsUnlock)
    #expect(runtime.snapshot.root.unlockID == unlockID)
    #expect(runtime.snapshot.root.macDisplayRecovery == nil)
    #expect(
      fixture.port.effects.dropFirst(beforeDisconnect).map(\.kind).contains(.refreshMacPresentation)
    )
    let release = try #require(runtime.snapshot.exhibition.releaseOperation)
    fixture.port.deliver(.surfaceReleased(release), source: .webSurface)

    if cancel {
      #expect(runtime.send(.unlockCancelled, from: .unlock).reply == .accepted)
      #expect(runtime.snapshot.root.mode == .safeHold)
      #expect(runtime.snapshot.exhibition.phase == .inactive)
    } else {
      runtime.send(.macDisplaysChanged([laptop, monitor]), from: .platform)
      #expect(runtime.snapshot.root.unlockID == unlockID)
      #expect(runtime.snapshot.root.macDisplayRecovery == nil)
      runtime.send(.passcodeEdited("fixture"), from: .unlock)
      #expect(runtime.send(.passcodeSubmitted, from: .unlock).reply == .accepted)
      let verification = try #require(runtime.snapshot.administration.verification)
      fixture.port.deliver(.credentialVerified(verification, succeeded: true), source: .credentials)
      let presentation = try #require(runtime.snapshot.root.presentationOperation)
      fixture.port.deliver(.presentationReleased(presentation), source: .platform)
      #expect(runtime.rootProps.props.showsAdministration)
    }
  }
}
