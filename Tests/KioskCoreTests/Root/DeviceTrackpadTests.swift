import Foundation
import KioskCore
import Testing

struct DeviceTrackpadTests {
  private func profile() throws -> KioskProfile {
    var profile = try fixtureProfile()
    profile.exhibitionDestination = .externalDisplay
    profile.externalInputMode = .deviceTrackpad
    profile.interaction.allowsScroll = true
    profile.interaction.allowsDrag = true
    return profile
  }

  private func root(mode: AppMode = .exhibiting) throws -> RootState {
    var state = RootState()
    state.mode = mode
    state.activeProfile = try profile()
    state.savedProfile = state.activeProfile
    state.credentialsConfigured = true
    state.guidedAccessEnabled = true
    state.mobileDisplays = .init(
      deviceAvailable: true, externalAvailable: true,
      supportsExhibitionWindow: false, externalDisplayOnly: true)
    state.externalPointer = .init(x: 0.5, y: 0.5)
    return state
  }

  private func input(
    _ state: RootState, _ input: ExternalTrackpadInput, generation: UInt64 = 4
  ) throws -> Transition<RootState> {
    try #require(
      handled(
        RootMediator.reduce(
          state, envelope(.externalTrackpadInput(input, generation: generation), source: .platform),
          context: .init(webAvailable: true, webGeneration: 4))))
  }

  @Test func guidedAccessAndDisplayOnlyAreRequiredBeforeStart() throws {
    var state = try root(mode: .administration)
    state.activeProfile = nil
    state.guidedAccessEnabled = nil
    #expect(!state.canRun(try profile()))
    #expect(
      handled(
        RootMediator.reduce(
          state, envelope(.startExhibitionRequested, source: .settings)))?.reply
        == .rejected(.unsupportedDisplays))
    state.guidedAccessEnabled = true
    #expect(
      handled(
        RootMediator.reduce(
          state, envelope(.startExhibitionRequested, source: .settings)))?.reply == .accepted)
    state.mobileDisplays = .init(
      deviceAvailable: true, externalAvailable: true, externalDisplayOnly: false)
    #expect(!state.canRun(try profile()))
  }

  @Test func relativeMovementPreservesCursorAcrossStrokesAndTapClicksThere() throws {
    let first = try input(try root(), .move(dx: 0.3, dy: -0.2))
    #expect(first.state.externalPointer == .init(x: 0.8, y: 0.3))
    #expect(first.effects.map(\.kind) == [.controlExternalWeb(.move(.init(x: 0.8, y: 0.3)))])
    let second = try input(first.state, .move(dx: 0.5, dy: 0))
    #expect(second.state.externalPointer == .init(x: 1, y: 0.3))
    let tap = try input(second.state, .tap)
    #expect(tap.effects.map(\.kind) == [.controlExternalWeb(.activate(.init(x: 1, y: 0.3)))])
    #expect(tap.state.externalPointer == second.state.externalPointer)
    #expect(tap.childControls == [.init(.exhibition, .visitorActivity)])
  }

  @Test func dragScrollAndCancellationHonorPolicyAndCurrentGeneration() throws {
    let pressed = try input(try root(), .press)
    #expect(pressed.state.externalButtonDown)
    #expect(pressed.effects.map(\.kind) == [.controlExternalWeb(.press(.init(x: 0.5, y: 0.5)))])
    let moved = try input(pressed.state, .move(dx: 0.1, dy: 0.1))
    #expect(moved.effects.map(\.kind) == [.controlExternalWeb(.move(.init(x: 0.6, y: 0.6)))])
    let cancelled = try input(moved.state, .scroll(dx: 0, dy: 30))
    #expect(!cancelled.state.externalButtonDown)
    #expect(cancelled.effects.map(\.kind) == [.controlExternalWeb(.cancelPress)])
    let scrolled = try input(cancelled.state, .scroll(dx: 0, dy: 25))
    #expect(scrolled.effects.map(\.kind) == [.controlExternalWeb(.scroll(dx: 0, dy: 25))])
    var noScroll = scrolled.state
    noScroll.activeProfile?.interaction.allowsScroll = false
    #expect(try input(noScroll, .scroll(dx: 0, dy: 25)).reply == .rejected(.invalidState))
    #expect(try input(noScroll, .move(dx: 0.1, dy: 0)).reply == .accepted)
    var noDrag = try root()
    noDrag.activeProfile?.interaction.allowsDrag = false
    let down = try input(noDrag, .press)
    #expect(try input(down.state, .move(dx: 0.1, dy: 0)).reply == .rejected(.invalidState))
    #expect(
      try input(down.state, .cancelPress).effects.map(\.kind)
        == [.controlExternalWeb(.cancelPress)])
    #expect(try input(try root(), .tap, generation: 3).reply == .rejected(.staleOperation))
  }

  @Test func losingGuidedAccessStopsWebAndRejectsLaterInput() throws {
    let state = try root()
    let held = try #require(
      handled(
        RootMediator.reduce(
          state, envelope(.guidedAccessStatusChanged(false), source: .platform))))
    #expect(held.state.mode == .safeHold)
    #expect(held.state.externalControlStopReason == .guidedAccessEnded)
    #expect(held.state.externalPointer == nil)
    #expect(held.childControls.contains(.init(.exhibition, .stopExhibition)))
    #expect(try input(held.state, .tap).reply == .rejected(.invalidState))
    let restored = try #require(
      handled(
        RootMediator.reduce(
          held.state, envelope(.guidedAccessStatusChanged(true), source: .platform))))
    #expect(restored.state.mode == .safeHold)
  }

  @Test func failedWebDeliveryStopsExhibitionWithInputReason() throws {
    let tapped = try input(try root(), .tap)
    let operation = try #require(tapped.effects.first?.token)
    let failed = try #require(
      handled(
        RootMediator.reduce(
          tapped.state,
          envelope(.externalWebControlDeliveryFailed(operation), source: .webSurface),
          context: .init(webAvailable: true, webGeneration: 4))))
    #expect(failed.state.mode == .safeHold)
    #expect(failed.state.externalControlStopReason == .inputDeliveryFailed)
    #expect(failed.childControls.contains(.init(.exhibition, .stopExhibition)))
  }

  @Test func oldProfileDefaultsToStandardInput() throws {
    let original = try fixtureProfile()
    let data = try JSONEncoder().encode(original)
    var value = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    value.removeValue(forKey: "externalInputMode")
    let old = try JSONSerialization.data(withJSONObject: value)
    #expect(try JSONDecoder().decode(KioskProfile.self, from: old).externalInputMode == .legacy)
  }

  @Test func remotePatchAndCatalogPreserveSelectedInputMode() throws {
    var original = try fixtureProfile()
    original.exhibitionDestination = .externalDisplay
    let patch = RemoteProfilePatch(
      baseRevision: original.revision, edits: [.externalInputMode(.deviceTrackpad)])
    let transmitted = try JSONDecoder().decode(
      RemoteProfilePatch.self, from: JSONEncoder().encode(patch))
    let updated = try #require(transmitted.apply(to: original))
    #expect(updated.externalInputMode == .deviceTrackpad)
    let snapshot = try #require(CatalogSnapshot(updated))
    let imported = try JSONDecoder().decode(
      CatalogSnapshot.self, from: JSONEncoder().encode(snapshot))
    #expect(imported.profile(revision: 1).externalInputMode == .deviceTrackpad)
  }
}
