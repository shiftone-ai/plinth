import Foundation
import KioskCore
import KioskRuntime
import Testing

@MainActor
struct SharedURLRuntimeTests {
  @Test func missingInputCannotReuseAPreviousCandidateAndCleanupCanBeRetried() throws {
    let fixture = RuntimeFixture()
    defer { fixture.runtime.stop() }
    fixture.runtime.send(
      .bootstrapped(profile: nil, credentialsConfigured: false, displayCount: 1), from: .root)
    let request = try fixture.receiveSharedURL()
    #expect(fixture.runtime.receiveSharedURL([]) == .rejected(.missingURL))
    #expect(fixture.runtime.snapshot.root.sharedURL.request == nil)
    #expect(fixture.runtime.snapshot.root.savedProfile == nil)
    #expect(fixture.runtime.snapshot.root.sharedURL.cleanupIDs == [request.id])
    fixture.port.deliver(
      .sharedURLRemovalCompleted(request.id, succeeded: false), source: .sharedURLInbox)
    #expect(fixture.runtime.snapshot.root.sharedURL.failure == .storage)
    let before = fixture.port.effects.count
    fixture.runtime.send(.sharedURLCancelled, from: .settings)
    #expect(
      fixture.port.effects.dropFirst(before).contains { $0.kind == .removeSharedURL(request.id) })
    #expect(
      fixture.runtime.send(.sharedURLReadRequested, from: .root).reply == .rejected(.invalidState))
    fixture.port.deliver(
      .sharedURLRemovalCompleted(request.id, succeeded: true), source: .sharedURLInbox)
    #expect(fixture.runtime.snapshot.root.sharedURL.cleanupIDs.isEmpty)
    #expect(fixture.runtime.send(.sharedURLReadRequested, from: .root).reply == .accepted)
  }

  @Test func cancellingAuthenticationDiscardsTheCandidateAndIgnoresLateVerification() throws {
    let fixture = RuntimeFixture()
    defer { fixture.runtime.stop() }
    try fixture.startExhibiting()
    let saved = fixture.runtime.snapshot.root.savedProfile
    let active = fixture.runtime.snapshot.root.activeProfile
    let request = try fixture.receiveSharedURL()
    fixture.runtime.send(.sharedURLTargetSelected(.thisDevice), from: .settings)
    fixture.runtime.send(.unlockRequested, from: .platform)
    fixture.runtime.send(.passcodeEdited("fixture"), from: .unlock)
    fixture.runtime.send(.passcodeSubmitted, from: .unlock)
    let verification = try #require(fixture.runtime.snapshot.administration.verification)
    fixture.runtime.send(.cancelAuthentication, from: .unlock)
    #expect(fixture.runtime.snapshot.root.sharedURL.request == nil)
    #expect(fixture.port.effects.contains { $0.kind == .removeSharedURL(request.id) })
    fixture.port.deliver(.credentialVerified(verification, succeeded: true), source: .credentials)
    #expect(!fixture.runtime.snapshot.root.administratorSession)
    #expect(fixture.runtime.snapshot.root.savedProfile == saved)
    #expect(fixture.runtime.snapshot.root.activeProfile == active)
  }

  @Test func appliesOnlyTheSelectedWebItemAndRequiresTheNormalSave() throws {
    let fixture = RuntimeFixture()
    defer { fixture.runtime.stop() }
    let first = ExhibitionItem(
      kind: .web, content: "https://example.com/first", advance: .after(seconds: 5))
    let image = ExhibitionItem(
      kind: .image, content: "https://example.com/image", advance: .after(seconds: 8))
    let last = ExhibitionItem(
      kind: .web, content: "https://example.com/last", advance: .after(seconds: 9))
    let original = KioskProfile(items: [first, image, last], navigation: .init(rules: []))
    try fixture.openSharedURLAdministration(profile: original)
    let saveCount = fixture.port.effects.filter {
      if case .saveProfile = $0.kind { return true }
      return false
    }.count
    let request = try fixture.receiveSharedURL()
    #expect(
      fixture.runtime.send(.sharedURLApplyRequested, from: .settings).reply
        == .rejected(.invalidState))
    #expect(
      fixture.runtime.send(.sharedURLTargetSelected(.thisDevice), from: .settings).reply
        == .accepted)
    #expect(
      fixture.runtime.send(.sharedURLItemSelected(image.id), from: .settings).reply
        == .rejected(.invalidProfile))
    #expect(
      fixture.runtime.send(.sharedURLItemSelected(last.id), from: .settings).reply == .accepted)
    #expect(fixture.runtime.send(.sharedURLApplyRequested, from: .settings).reply == .accepted)
    var expected = original
    expected.items[2].content = request.url
    #expect(fixture.runtime.snapshot.administration.draft?.validatedProfile == expected)
    #expect(fixture.runtime.snapshot.root.savedProfile == original)
    #expect(fixture.runtime.snapshot.root.sharedURL.request == nil)
    #expect(fixture.port.effects.contains { $0.kind == .removeSharedURL(request.id) })
    #expect(
      fixture.port.effects.filter {
        if case .saveProfile = $0.kind { return true }
        return false
      }.count == saveCount)
    #expect(fixture.runtime.send(.saveDraftRequested, from: .settings).reply == .accepted)
    let pending = try #require(fixture.runtime.snapshot.root.pendingProfile)
    let operation = try #require(fixture.runtime.snapshot.root.saveOperation)
    #expect(pending.items == expected.items)
    #expect(pending.navigation == original.navigation)
    #expect(fixture.runtime.snapshot.root.savedProfile == original)
    fixture.port.deliver(.profileSaved(operation, pending), source: .profileRepository)
    #expect(fixture.runtime.snapshot.root.savedProfile == pending)
  }

  @Test func preservesUnsavedChangesUntilTheyAreReviewedAndDiscarded() throws {
    let fixture = RuntimeFixture()
    defer { fixture.runtime.stop() }
    let original = try fixture.profile()
    try fixture.openSharedURLAdministration(profile: original)
    fixture.runtime.send(.draftEdited(.idleTimeoutText("25")), from: .settings)
    let before = fixture.runtime.snapshot.administration.draft
    _ = try fixture.receiveSharedURL()
    fixture.runtime.send(.sharedURLTargetSelected(.thisDevice), from: .settings)
    fixture.runtime.send(.sharedURLItemSelected(original.items[0].id), from: .settings)
    #expect(
      fixture.runtime.send(.sharedURLApplyRequested, from: .settings).reply
        == .rejected(.unsavedDraft))
    #expect(fixture.runtime.snapshot.administration.draft == before)
    fixture.runtime.send(.sharedURLExistingDraftReviewRequested, from: .settings)
    #expect(fixture.runtime.snapshot.root.sharedURL.reviewingExistingDraft)
    fixture.runtime.send(.discardDraftRequested, from: .settings)
    fixture.runtime.send(.sharedURLReviewResumed, from: .settings)
    #expect(fixture.runtime.send(.sharedURLApplyRequested, from: .settings).reply == .accepted)
    #expect(
      fixture.runtime.snapshot.administration.draft?.profile.idleTimeout == original.idleTimeout)
  }

  @Test func doesNotBypassAuthenticationOrChangeTheExhibition() throws {
    let fixture = RuntimeFixture()
    defer { fixture.runtime.stop() }
    try fixture.startExhibiting()
    let before = fixture.runtime.snapshot
    let webID = try #require(before.root.savedProfile?.items.first?.id)
    _ = try fixture.receiveSharedURL()
    fixture.runtime.send(.sharedURLTargetSelected(.thisDevice), from: .settings)
    #expect(
      fixture.runtime.send(
        .sharedURLItemSelected(webID), from: .settings
      ).reply == .rejected(.invalidProfile))
    #expect(
      fixture.runtime.send(.sharedURLApplyRequested, from: .settings).reply
        == .rejected(.invalidState))
    #expect(fixture.runtime.snapshot.root.savedProfile == before.root.savedProfile)
    #expect(fixture.runtime.snapshot.root.activeProfile == before.root.activeProfile)
    #expect(fixture.runtime.snapshot.exhibition == before.exhibition)
    fixture.runtime.send(.sharedURLCancelled, from: .settings)
    #expect(fixture.runtime.snapshot.root.sharedURL.request == nil)
  }

  @Test func rejectsExpiredCandidatesAndLateInboxReplies() throws {
    let fixture = RuntimeFixture()
    defer { fixture.runtime.stop() }
    fixture.runtime.send(
      .bootstrapped(profile: try fixture.profile(), credentialsConfigured: false, displayCount: 1),
      from: .root)
    let request = try fixture.receiveSharedURL()
    fixture.runtime.send(.sharedURLTargetSelected(.thisDevice), from: .settings)
    let expiry = try #require(fixture.runtime.snapshot.root.sharedURL.expiryOperation)
    fixture.clock.advance(by: 300)
    #expect(
      fixture.runtime.send(.sharedURLApplyRequested, from: .settings).reply
        == .rejected(.invalidState))
    fixture.port.deliver(.sharedURLDeadlineReached(expiry), source: .idleClock)
    #expect(fixture.runtime.snapshot.root.sharedURL.failure == .expired)
    #expect(fixture.port.effects.contains { $0.kind == .removeSharedURL(request.id) })
    #expect(
      fixture.runtime.send(.sharedURLReadRequested, from: .root).reply == .rejected(.invalidState))
    fixture.port.deliver(
      .sharedURLRemovalCompleted(request.id, succeeded: true), source: .sharedURLInbox)
    let second = try fixture.receiveSharedURL()
    fixture.runtime.send(.sharedURLTargetSelected(.thisDevice), from: .settings)
    fixture.runtime.send(.sharedURLCancelled, from: .settings)
    #expect(fixture.runtime.snapshot.root.sharedURL.request == nil)
    fixture.port.deliver(
      .sharedURLRemovalCompleted(second.id, succeeded: true), source: .sharedURLInbox)
    fixture.runtime.send(.sharedURLReadRequested, from: .root)
    let operation = try #require(fixture.runtime.snapshot.root.sharedURL.operation)
    fixture.runtime.send(.sharedURLCancelled, from: .settings)
    fixture.port.deliver(
      .sharedURLInboxLoaded(
        operation, request, receivedAt: request.receivedAt, deviceName: "Fixture",
        profileModifiedAt: nil),
      source: .sharedURLInbox)
    #expect(fixture.runtime.snapshot.root.sharedURL.request == nil)
  }
}

extension RuntimeFixture {
  func openSharedURLAdministration(profile: KioskProfile) throws {
    runtime.send(
      .bootstrapped(profile: nil, credentialsConfigured: false, displayCount: 1), from: .root)
    runtime.send(.draftChanged(ProfileDraft(profile: profile)), from: .settings)
    try #require(runtime.send(.saveDraftRequested, from: .settings).reply == .accepted)
    let pending = try #require(runtime.snapshot.root.pendingProfile)
    let operation = try #require(runtime.snapshot.root.saveOperation)
    port.deliver(.profileSaved(operation, pending), source: .profileRepository)
    try #require(runtime.snapshot.root.mode == .administration)
  }

  func receiveSharedURL(_ value: String = "https://example.com/shared?token=fixture#part") throws
    -> SharedURLRequest
  {
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let request = try SharedURLRequest(urls: [value], at: date)
    try #require(runtime.send(.sharedURLReadRequested, from: .root).reply == .accepted)
    let operation = try #require(runtime.snapshot.root.sharedURL.operation)
    port.deliver(
      .sharedURLInboxLoaded(
        operation, request, receivedAt: date, deviceName: "Fixture", profileModifiedAt: date),
      source: .sharedURLInbox)
    try #require(runtime.snapshot.root.sharedURL.request == request)
    return request
  }
}
