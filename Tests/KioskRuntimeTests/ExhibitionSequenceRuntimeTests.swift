import Foundation
import KioskCore
import KioskRuntime
import Testing

@MainActor
struct ExhibitionSequenceRuntimeTests {
  @Test(arguments: [ExhibitionItem.Kind.image, .video, .hls, .html])
  func shortcutRestartsFromTheFirstItemWhileNonWebContentRejectsVisitorInput(
    _ kind: ExhibitionItem.Kind
  ) throws {
    let fixture = RuntimeFixture()
    var value = profile()
    value.items[1] = .init(
      kind: kind, content: kind == .html ? "<p>Media</p>" : "https://example.com/reference",
      advance: kind == .video ? .videoEnd(maximumDuration: 8) : .after(seconds: 8))
    try start(fixture, profile: value)
    try ready(fixture)
    fixture.clock.advance(by: 5)
    fixture.port.deliver(
      .itemDeadlineReached(try #require(fixture.runtime.snapshot.exhibition.itemOperation)),
      source: .idleClock)
    try releaseAndCreate(fixture)
    try ready(fixture)
    #expect(fixture.runtime.snapshot.exhibition.currentItemIndex == 1)
    let input = fixture.runtime.send(.nativeInput(.primaryDown, .web), from: .platform)
    if case .input(let decision) = input.reply {
      #expect(!decision.passes)
    } else {
      Issue.record("Expected an input decision")
    }
    #expect(fixture.runtime.send(.shortcutResetRequested, from: .platform).reply == .accepted)
    #expect(fixture.runtime.snapshot.exhibition.phase == .quiescing)
    try releaseAndCreate(fixture)
    try ready(fixture)
    #expect(fixture.runtime.snapshot.exhibition.currentItemIndex == 0)
    #expect(fixture.runtime.snapshot.exhibition.currentItem?.id == value.items[0].id)
    #expect(fixture.runtime.snapshot.root.activeProfile == value)
  }

  @Test func waitsForReadinessThenReleasesEachItemBeforeAdvancingAndLooping() throws {
    let fixture = RuntimeFixture()
    let profile = profile()
    try start(fixture, profile: profile)
    #expect(fixture.runtime.snapshot.exhibition.currentItem?.id == profile.items[0].id)
    #expect(fixture.runtime.snapshot.exhibition.itemDeadline == nil)
    fixture.clock.advance(by: 20)
    try ready(fixture)
    #expect(fixture.runtime.snapshot.exhibition.itemDeadline == 25)
    fixture.clock.advance(by: 5)
    let old = fixture.runtime.snapshot.exhibition
    let oldOperation = try #require(old.operation)
    fixture.port.deliver(.itemDeadlineReached(try #require(old.itemOperation)), source: .idleClock)
    #expect(fixture.runtime.snapshot.exhibition.phase == .quiescing)
    #expect(fixture.runtime.snapshot.exhibition.inputAvailable == false)
    #expect(fixture.runtime.snapshot.exhibition.currentItem?.id == profile.items[1].id)
    #expect(fixture.port.effects.contains { $0.kind == .cancelOperation(oldOperation) })
    #expect(fixture.port.effects.last?.kind == .releaseSurface(generation: old.generation))
    try releaseAndCreate(fixture)
    #expect(
      fixture.port.effects.last?.kind == .loadItem(profile.items[1], navigation: profile.navigation)
    )
    try ready(fixture)
    #expect(fixture.runtime.snapshot.exhibition.itemDeadline == 33)
    let video = try #require(fixture.runtime.snapshot.exhibition.operation)
    fixture.port.deliver(.itemEnded(video), source: .webSurface)
    try releaseAndCreate(fixture)
    try ready(fixture)
    #expect(fixture.runtime.snapshot.exhibition.currentItem?.id == profile.items[2].id)
    fixture.clock.advance(by: 3)
    fixture.port.deliver(
      .itemDeadlineReached(try #require(fixture.runtime.snapshot.exhibition.itemOperation)),
      source: .idleClock)
    try releaseAndCreate(fixture)
    try ready(fixture)
    #expect(fixture.runtime.snapshot.exhibition.currentItem?.id == profile.items[0].id)
    #expect(fixture.runtime.snapshot.exhibition.lap == 1)
    #expect(fixture.runtime.snapshot.root.activeProfile == profile)
  }

  @Test func rearmingAnEarlyDeadlineDoesNotRestartTheDuration() throws {
    let fixture = RuntimeFixture()
    try start(fixture, profile: profile())
    try ready(fixture)
    let oldTimer = try #require(fixture.runtime.snapshot.exhibition.itemOperation)
    fixture.clock.advance(by: 4)
    fixture.port.deliver(.itemDeadlineReached(oldTimer), source: .idleClock)
    #expect(fixture.runtime.snapshot.exhibition.itemDeadline == 5)
    #expect(fixture.port.effects.last?.kind == .scheduleItem(deadline: 5))
    #expect(fixture.runtime.snapshot.exhibition.itemOperation != oldTimer)
    try ready(fixture)
    #expect(fixture.runtime.snapshot.exhibition.itemDeadline == 5)
  }

  @Test func anOldEndAndDeadlineCannotSkipTheNextItem() throws {
    let fixture = RuntimeFixture()
    var value = profile()
    value.items.swapAt(0, 1)
    try start(fixture, profile: value)
    try ready(fixture)
    let old = fixture.runtime.snapshot.exhibition
    fixture.port.deliver(.itemEnded(try #require(old.operation)), source: .webSurface)
    try releaseAndCreate(fixture)
    try ready(fixture)
    let current = fixture.runtime.snapshot.exhibition
    for (event, source) in [
      (Event.itemEnded(try #require(old.operation)), NodeID.webSurface),
      (.itemDeadlineReached(try #require(old.itemOperation)), .idleClock),
      (.webFailed(try #require(old.operation), .network), .webSurface),
    ] {
      fixture.port.deliver(event, source: source)
      #expect(fixture.runtime.snapshot.exhibition == current)
    }
  }

  @Test func videoTimeLimitWinsWhenTheEndHasNotArrived() throws {
    let fixture = RuntimeFixture()
    var value = profile()
    value.items.swapAt(0, 1)
    try start(fixture, profile: value)
    try ready(fixture)
    fixture.clock.advance(by: 8)
    fixture.port.deliver(
      .itemDeadlineReached(try #require(fixture.runtime.snapshot.exhibition.itemOperation)),
      source: .idleClock)
    #expect(fixture.runtime.snapshot.exhibition.currentItem?.id == value.items[1].id)
    #expect(fixture.runtime.snapshot.exhibition.phase == .quiescing)
  }

  @Test func singleVideoLoopsAtEndAndSingleWebStays() throws {
    let fixture = RuntimeFixture()
    let video = ExhibitionItem(kind: .video, content: "https://example.com/movie.mp4")
    let value = KioskProfile(items: [video], navigation: .init(rules: []))
    try start(fixture, profile: value)
    try ready(fixture)
    #expect(fixture.runtime.snapshot.exhibition.itemOperation == nil)
    fixture.port.deliver(
      .itemEnded(try #require(fixture.runtime.snapshot.exhibition.operation)), source: .webSurface)
    try releaseAndCreate(fixture)
    try ready(fixture)
    #expect(fixture.runtime.snapshot.exhibition.currentItem == video)
    #expect(fixture.runtime.snapshot.exhibition.lap == 1)
    let webFixture = RuntimeFixture()
    try webFixture.startExhibiting()
    #expect(webFixture.runtime.snapshot.exhibition.itemOperation == nil)
  }

  @Test func automaticAdvanceKeepsTheVisitorsOriginalIdleDeadline() throws {
    let fixture = RuntimeFixture()
    var value = profile()
    value.idleTimeout = 12
    try start(fixture, profile: value)
    try ready(fixture)
    fixture.runtime.send(.nativeInput(.cursorMoved, .web), from: .platform)
    #expect(fixture.runtime.snapshot.exhibition.idleDeadline == 12)
    fixture.clock.advance(by: 5)
    fixture.port.deliver(
      .itemDeadlineReached(try #require(fixture.runtime.snapshot.exhibition.itemOperation)),
      source: .idleClock)
    try releaseAndCreate(fixture)
    try ready(fixture)
    #expect(fixture.runtime.snapshot.exhibition.idleDeadline == 12)
    fixture.clock.advance(by: 7)
    fixture.port.deliver(
      .idleDeadlineReached(try #require(fixture.runtime.snapshot.exhibition.idleOperation)),
      source: .idleClock)
    #expect(fixture.runtime.snapshot.exhibition.currentItemIndex == 0)
    #expect(fixture.runtime.snapshot.exhibition.itemOperation == nil)
    #expect(fixture.runtime.snapshot.exhibition.idleOperation == nil)
    #expect(fixture.runtime.snapshot.exhibition.resetMode == .newVisitorSession)
  }

  @Test func idleExpirationDuringReleaseRestartsAtTheFirstItem() throws {
    let fixture = RuntimeFixture()
    var value = profile()
    value.idleTimeout = 5
    try start(fixture, profile: value)
    try ready(fixture)
    fixture.runtime.send(.nativeInput(.cursorMoved, .web), from: .platform)
    fixture.clock.advance(by: 5)
    fixture.port.deliver(
      .itemDeadlineReached(try #require(fixture.runtime.snapshot.exhibition.itemOperation)),
      source: .idleClock)
    #expect(fixture.runtime.snapshot.exhibition.currentItemIndex == 1)
    fixture.port.deliver(
      .idleDeadlineReached(try #require(fixture.runtime.snapshot.exhibition.idleOperation)),
      source: .idleClock)
    try releaseAndCreate(fixture)
    try ready(fixture)
    #expect(fixture.runtime.snapshot.exhibition.currentItemIndex == 0)
    #expect(fixture.runtime.snapshot.exhibition.idleDeadline == nil)
  }

  @Test func skipsNonRetryableItemsAndStopsAfterEveryItemFails() throws {
    let fixture = RuntimeFixture()
    try start(fixture, profile: profile())
    for index in 0..<3 {
      let operation = try #require(fixture.runtime.snapshot.exhibition.operation)
      fixture.port.deliver(.webFailed(operation, .tls), source: .webSurface)
      #expect(fixture.runtime.snapshot.exhibition.retryOperation == nil)
      if index < 2 {
        #expect(fixture.runtime.snapshot.exhibition.currentItemIndex == index + 1)
        try releaseAndCreate(fixture)
      }
    }
    #expect(fixture.runtime.snapshot.root.mode == .safeHold)
    #expect(fixture.runtime.snapshot.exhibition.failedItems.isEmpty)
  }

  @Test func aSuccessfulItemClearsTheFailureRecord() throws {
    let fixture = RuntimeFixture()
    try start(fixture, profile: profile())
    fixture.port.deliver(
      .webFailed(try #require(fixture.runtime.snapshot.exhibition.operation), .policyDenied),
      source: .webSurface)
    #expect(fixture.runtime.snapshot.exhibition.failedItems.count == 1)
    try releaseAndCreate(fixture)
    try ready(fixture)
    #expect(fixture.runtime.snapshot.exhibition.failedItems.isEmpty)
  }

  @Test func retryReopensTheCurrentItemAndAdvancesAfterTheLimit() throws {
    let fixture = RuntimeFixture()
    var value = profile()
    value.recovery = .init(maximumAttempts: 1, delay: 2)
    value.idleTimeout = 12
    try start(fixture, profile: value)
    try ready(fixture)
    fixture.runtime.send(.nativeInput(.cursorMoved, .web), from: .platform)
    let id = try #require(fixture.runtime.snapshot.exhibition.currentItem?.id)
    fixture.port.deliver(
      .webFailed(try #require(fixture.runtime.snapshot.exhibition.operation), .network),
      source: .webSurface)
    #expect(fixture.runtime.snapshot.exhibition.idleDeadline == 12)
    let release = try #require(fixture.runtime.snapshot.exhibition.releaseOperation)
    fixture.port.deliver(.surfaceReleased(release), source: .webSurface)
    fixture.clock.advance(by: 2)
    fixture.port.deliver(
      .retryDeadlineReached(try #require(fixture.runtime.snapshot.exhibition.retryOperation)),
      source: .idleClock)
    fixture.port.deliver(
      .surfaceCreated(try #require(fixture.runtime.snapshot.exhibition.operation)),
      source: .webSurface)
    #expect(fixture.runtime.snapshot.exhibition.currentItem?.id == id)
    #expect(fixture.runtime.snapshot.exhibition.idleDeadline == 12)
    fixture.port.deliver(
      .webFailed(try #require(fixture.runtime.snapshot.exhibition.operation), .network),
      source: .webSurface)
    #expect(fixture.runtime.snapshot.exhibition.currentItemIndex == 1)
    #expect(fixture.runtime.snapshot.exhibition.retryAttempt == 0)
  }

  @Test func aPressOnTheOldItemDoesNotBlockInputOnTheNextWebItem() throws {
    let fixture = RuntimeFixture()
    var value = profile()
    value.items[1].kind = .web
    value.items[1].advance = .after(seconds: 8)
    try start(fixture, profile: value)
    try ready(fixture)
    let first = fixture.runtime.send(.nativeInput(.primaryDown, .web), from: .platform)
    if case .input(let decision) = first.reply {
      #expect(decision.passes)
    } else {
      Issue.record("Expected an input decision")
    }
    fixture.clock.advance(by: 5)
    fixture.port.deliver(
      .itemDeadlineReached(try #require(fixture.runtime.snapshot.exhibition.itemOperation)),
      source: .idleClock)
    try releaseAndCreate(fixture)
    try ready(fixture)
    let second = fixture.runtime.send(.nativeInput(.primaryDown, .web), from: .platform)
    if case .input(let decision) = second.reply {
      #expect(decision.passes)
    } else {
      Issue.record("Expected an input decision")
    }
  }

  private func start(_ fixture: RuntimeFixture, profile: KioskProfile) throws {
    fixture.runtime.send(
      .bootstrapped(profile: profile, credentialsConfigured: true, displayCount: 1), from: .root)
    fixture.port.deliver(
      .presentationApplied(try #require(fixture.runtime.snapshot.root.presentationOperation)),
      source: .platform)
    fixture.port.deliver(
      .surfaceCreated(try #require(fixture.runtime.snapshot.exhibition.operation)),
      source: .webSurface)
  }

  private func ready(_ fixture: RuntimeFixture) throws {
    fixture.port.deliver(
      .itemReady(try #require(fixture.runtime.snapshot.exhibition.operation)), source: .webSurface)
    try #require(fixture.runtime.snapshot.exhibition.phase == .ready)
  }

  private func releaseAndCreate(_ fixture: RuntimeFixture) throws {
    fixture.port.deliver(
      .surfaceReleased(try #require(fixture.runtime.snapshot.exhibition.releaseOperation)),
      source: .webSurface)
    fixture.port.deliver(
      .surfaceCreated(try #require(fixture.runtime.snapshot.exhibition.operation)),
      source: .webSurface)
  }

  private func profile() -> KioskProfile {
    KioskProfile(
      items: [
        .init(kind: .web, content: "https://example.com/home", advance: .after(seconds: 5)),
        .init(
          kind: .video, content: "https://example.com/movie.mp4",
          advance: .videoEnd(maximumDuration: 8)),
        .init(kind: .html, content: "<p>Welcome</p>", advance: .after(seconds: 3)),
      ], navigation: .init(rules: []))
  }
}
