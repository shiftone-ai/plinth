import KioskCore
import Testing

struct ItemPreloadTests {
  @Test(arguments: [
    (ExhibitionItem.Kind.image, true), (.video, true), (.web, false), (.hls, false), (.html, false),
  ])
  func onlyAnImageOrVideoThatComesNextIsPreloadedOnceTheCurrentItemIsReady(
    _ kind: ExhibitionItem.Kind, preloaded: Bool
  ) throws {
    let next = item(kind, "https://next.example.com/media")
    let ready = try showing([item(.image, "https://example.com/a"), next])
    #expect(ready.effects.map(\.kind).contains(.preloadItem(next)) == preloaded)
  }

  @Test func activationNamesTheVideosOfTheSequence() throws {
    let started = try reduce(
      .init(),
      .activateExhibition(
        profile([item(.image, "https://example.com/a"), item(.video, "https://example.com/b")])),
      .root, id: 1)
    #expect(
      started.effects.map(\.kind).contains(
        .beginVideoSequence(addresses: ["https://example.com/b"])))
  }

  @Test func aPreloadContinuesIntoItsTurnAndItsLoadDeadlineStartsThen() throws {
    let ready = try showing([
      item(.image, "https://example.com/a"), item(.video, "https://example.com/b"),
    ]).state
    let preload = try #require(ready.preload)
    let advanced = try advance(ready, now: 200)
    #expect(advanced.state.preload == preload)
    #expect(!advanced.effects.map(\.kind).contains(.cancelOperation(preload.operation)))
    let released = try reduce(
      advanced.state, .surfaceReleased(try requireToken(advanced.state.releaseOperation)),
      .webSurface, id: 5, now: 200)
    let created = try reduce(
      released.state, .surfaceCreated(try requireToken(released.state.operation)), .webSurface,
      id: 6, now: 200)
    #expect(created.effects.map(\.kind).contains(.scheduleItemLoad(deadline: 500)))
  }

  @Test func stoppingOrReturningToAnotherItemCancelsThePreload() throws {
    let ready = try showing([
      item(.image, "https://example.com/a"), item(.video, "https://example.com/b"),
    ]).state
    let preload = try #require(ready.preload)
    for event in [Event.stopExhibition, .resetExhibition(.newVisitorSession)] {
      let left = try reduce(ready, event, .root, id: 4)
      #expect(left.state.preload == nil)
      #expect(left.effects.map(\.kind).contains(.cancelOperation(preload.operation)))
    }
  }

  @Test func retryingTheCurrentItemKeepsThePreloadOfTheNext() throws {
    let ready = try showing([
      item(.video, "https://example.com/a"), item(.video, "https://example.com/b"),
    ]).state
    let preload = try #require(ready.preload)
    let retrying = try reduce(
      ready, .webFailed(try requireToken(ready.operation), .decoding), .webSurface, id: 4)
    #expect(retrying.state.phase == .recovering)
    #expect(retrying.state.preload == preload)
    #expect(!retrying.effects.map(\.kind).contains(.cancelOperation(preload.operation)))
  }

  @Test func aPreloadMayOnlyReachTheOriginsOfItsOwnItem() throws {
    let ready = try showing([
      item(.image, "https://current.example.com/a"), item(.video, "https://next.example.com/b"),
    ]).state
    let preload = try #require(ready.preload).operation
    for (address, reply) in [
      ("https://next.example.com/moved", Reply.navigation(.allow)),
      ("https://current.example.com/moved", .navigation(.cancel(.urlBlocked))),
    ] {
      let requested = try reduce(
        ready, .mediaReferenceRequested(url: address, preload), .webSurface, id: 4)
      #expect(requested.reply == reply)
    }
    let stopped = try reduce(ready, .stopExhibition, .root, id: 5).state
    #expect(
      try reduce(
        stopped, .mediaReferenceRequested(url: "https://next.example.com/moved", preload),
        .webSurface, id: 6
      ).reply == .navigation(.cancel(.staleOperation)))
  }

  private func item(_ kind: ExhibitionItem.Kind, _ content: String) -> ExhibitionItem {
    .init(
      kind: kind, content: content,
      advance: kind == .video ? .videoEnd(maximumDuration: 5) : .after(seconds: 5))
  }

  private func profile(_ items: [ExhibitionItem]) -> KioskProfile {
    KioskProfile(items: items, navigation: .init(rules: []))
  }

  private func showing(_ items: [ExhibitionItem]) throws -> Transition<ExhibitionState> {
    let started = try reduce(.init(), .activateExhibition(profile(items)), .root, id: 1)
    let created = try reduce(
      started.state, .surfaceCreated(try requireToken(started.state.operation)), .webSurface,
      id: 2)
    return try reduce(
      created.state, .itemReady(try requireToken(created.state.operation)), .webSurface, id: 3)
  }

  private func advance(_ state: ExhibitionState, now: Double) throws
    -> Transition<ExhibitionState>
  {
    try reduce(
      state, .itemDeadlineReached(try requireToken(state.itemOperation)), .idleClock, id: 4,
      now: now)
  }

  private func reduce(
    _ state: ExhibitionState, _ event: Event, _ source: NodeID, id: UInt64, now: Double = 10
  ) throws -> Transition<ExhibitionState> {
    try #require(
      handled(
        ExhibitionMediator.reduce(state, envelope(event, source: source, id: id, now: now))))
  }
}
