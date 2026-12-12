import KioskCore
import Testing

@MainActor
struct DeviceTrackpadRuntimeTests {
  private func exhibitingFixture() throws -> (fixture: RuntimeFixture, generation: UInt64) {
    let fixture = RuntimeFixture()
    var profile = try fixture.profile()
    profile.exhibitionDestination = .externalDisplay
    profile.externalInputMode = .deviceTrackpad
    profile.interaction.allowsScroll = true
    profile.interaction.allowsDrag = true
    fixture.runtime.send(
      .mobileDisplaysChanged(
        .init(
          deviceAvailable: true, externalAvailable: true,
          supportsExhibitionWindow: false, externalDisplayOnly: true)),
      from: .platform)
    fixture.runtime.send(.guidedAccessStatusChanged(true), from: .platform)
    fixture.runtime.send(
      .bootstrapped(profile: profile, credentialsConfigured: true, displayCount: 2), from: .root)
    let presentation = try #require(fixture.runtime.snapshot.root.presentationOperation)
    fixture.port.deliver(.presentationApplied(presentation), source: .platform)
    let create = try #require(fixture.runtime.snapshot.exhibition.operation)
    fixture.port.deliver(.surfaceCreated(create), source: .webSurface)
    let load = try #require(fixture.runtime.snapshot.exhibition.operation)
    fixture.port.deliver(.webCommitted(load, url: profile.startURL), source: .webSurface)
    fixture.port.deliver(.webFinished(load), source: .webSurface)
    #expect(fixture.runtime.snapshot.root.mode == .exhibiting)
    return (fixture, fixture.runtime.snapshot.exhibition.generation)
  }

  @Test func deviceInputReachesCurrentExternalWebAndStopsWhenGuidedAccessEnds() throws {
    let (fixture, generation) = try exhibitingFixture()
    defer { fixture.runtime.stop() }

    #expect(
      fixture.runtime.send(
        .externalTrackpadInput(.move(dx: 0.2, dy: -0.1), generation: generation),
        from: .platform
      ).reply == .accepted)
    #expect(
      fixture.runtime.send(
        .externalTrackpadInput(.tap, generation: generation), from: .platform
      ).reply == .accepted)
    #expect(
      fixture.port.effects.map(\.kind).contains(
        .controlExternalWeb(.move(.init(x: 0.7, y: 0.4)))))
    #expect(
      fixture.port.effects.map(\.kind).contains(
        .controlExternalWeb(.activate(.init(x: 0.7, y: 0.4)))))

    fixture.runtime.send(.guidedAccessStatusChanged(false), from: .platform)
    #expect(fixture.runtime.snapshot.root.mode == .safeHold)
    #expect(fixture.runtime.rootProps.props.externalControlStopReason == .guidedAccessEnded)
    let delivered = fixture.port.effects.count
    #expect(
      fixture.runtime.send(
        .externalTrackpadInput(.tap, generation: generation), from: .platform
      ).reply
        == .rejected(.staleOperation))
    #expect(fixture.port.effects.count == delivered)
    #expect(fixture.runtime.rootProps.props.mode == .safeHold)
  }

  @Test func pressedScrollCancelsDragAndDisconnectedDisplayStopsDelivery() throws {
    let (fixture, generation) = try exhibitingFixture()
    defer { fixture.runtime.stop() }
    let runtime = fixture.runtime
    #expect(
      runtime.send(.externalTrackpadInput(.press, generation: generation), from: .platform).reply
        == .accepted)
    #expect(
      runtime.send(
        .externalTrackpadInput(.move(dx: 0.1, dy: 0), generation: generation), from: .platform
      ).reply == .accepted)
    #expect(
      runtime.send(
        .externalTrackpadInput(.scroll(dx: 0, dy: 30), generation: generation), from: .platform
      ).reply == .accepted)
    #expect(!runtime.snapshot.root.externalButtonDown)
    #expect(fixture.port.effects.last?.kind == .controlExternalWeb(.cancelPress))
    #expect(
      runtime.send(
        .externalTrackpadInput(.scroll(dx: 0, dy: 25), generation: generation), from: .platform
      ).reply == .accepted)
    #expect(fixture.port.effects.last?.kind == .controlExternalWeb(.scroll(dx: 0, dy: 25)))
    let delivered = fixture.port.effects.count
    #expect(
      runtime.send(.externalTrackpadInput(.tap, generation: generation + 1), from: .platform)
        .reply == .rejected(.staleOperation))
    #expect(fixture.port.effects.count == delivered)
    runtime.send(
      .mobileDisplaysChanged(
        .init(deviceAvailable: true, externalAvailable: false, externalDisplayOnly: true)),
      from: .platform)
    #expect(runtime.snapshot.root.mode == .safeHold)
    #expect(
      runtime.send(.externalTrackpadInput(.tap, generation: generation), from: .platform).reply
        != .accepted)
  }
}
