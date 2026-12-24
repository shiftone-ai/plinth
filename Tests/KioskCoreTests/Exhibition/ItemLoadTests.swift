import KioskCore
import Testing

struct ItemLoadTests {
  @Test(arguments: [(ExhibitionItem.Kind.image, 60.0), (.video, 300), (.hls, 60)])
  func aMediaItemThatIsNotReadyByTheDeadlineFailsAndRetries(
    _ kind: ExhibitionItem.Kind, timeout: Double
  ) throws {
    let deadline = 10 + timeout
    let loading = try load(kind)
    let timer = try requireToken(loading.itemLoadOperation)
    let early = try reduce(
      loading, .itemLoadDeadlineReached(timer), .idleClock, id: 3, now: deadline - 1)
    #expect(early.state.phase == .preparing)
    #expect(early.effects.map(\.kind) == [.scheduleItemLoad(deadline: deadline)])
    let expired = try reduce(
      early.state, .itemLoadDeadlineReached(try requireToken(early.state.itemLoadOperation)),
      .idleClock, id: 4, now: deadline)
    #expect(expired.state.phase == .recovering)
    #expect(expired.state.retryAttempt == 1)
    #expect(
      expired.effects.map(\.kind).contains(
        .cancelOperation(try requireToken(loading.operation))))
    #expect(
      expired.effects.map(\.kind).contains(.releaseSurface(generation: loading.generation)))
  }

  @Test func readinessCancelsOnlyTheLoadDeadline() throws {
    let loading = try load(.video)
    let timer = try requireToken(loading.itemLoadOperation)
    let ready = try reduce(
      loading, .itemReady(try requireToken(loading.operation)), .webSurface, id: 3, now: 20)
    #expect(timer != loading.operation)
    #expect(ready.effects.map(\.kind) == [.cancelOperation(timer)])
    let late = try reduce(
      ready.state, .itemLoadDeadlineReached(timer), .idleClock, id: 4, now: 310)
    #expect(late.reply == .rejected(.staleOperation))
    #expect(late.state == ready.state)
  }

  @Test func downloadedVideosAreRemovedOnlyWhenTheExhibitionStops() throws {
    let loading = try load(.video)
    let ready = try reduce(
      loading, .itemReady(try requireToken(loading.operation)), .webSurface, id: 3
    ).state
    let looped = try reduce(
      ready, .itemEnded(try requireToken(ready.operation)), .webSurface, id: 4)
    let next = try reduce(
      looped.state, .surfaceReleased(try requireToken(looped.state.releaseOperation)),
      .webSurface, id: 5)
    #expect(!(looped.effects + next.effects).map(\.kind).contains(.removeDownloadedVideos))
    let stopped = try reduce(next.state, .stopExhibition, .root, id: 6)
    let released = try reduce(
      stopped.state, .surfaceReleased(try requireToken(stopped.state.releaseOperation)),
      .webSurface, id: 7)
    #expect(released.state.phase == .inactive)
    #expect(released.effects.map(\.kind) == [.removeDownloadedVideos])
  }

  private func load(_ kind: ExhibitionItem.Kind) throws -> ExhibitionState {
    let profile = KioskProfile(
      items: [.init(kind: kind, content: "https://example.com/media")],
      navigation: .init(rules: []))
    let started = try reduce(.init(), .activateExhibition(profile), .root, id: 1, now: 10)
    return try reduce(
      started.state, .surfaceCreated(try requireToken(started.state.operation)), .webSurface,
      id: 2, now: 10
    ).state
  }

  private func reduce(
    _ state: ExhibitionState, _ event: Event, _ source: NodeID, id: UInt64, now: Double = 10
  ) throws -> Transition<ExhibitionState> {
    try #require(
      handled(
        ExhibitionMediator.reduce(state, envelope(event, source: source, id: id, now: now))))
  }
}
