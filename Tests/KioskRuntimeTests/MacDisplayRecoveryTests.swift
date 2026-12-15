import KioskCore
import KioskRuntime
import Testing

@MainActor
struct MacDisplayRecoveryTests {
  private let monitor = DisplayDescriptor(id: "A", name: "Projector", builtIn: false)
  private let dummy = DisplayDescriptor(id: "B", name: "Dummy", builtIn: false)
  private let laptop = DisplayDescriptor(id: "C", name: "Built-in", builtIn: true)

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
}
