import AppKit
import Foundation
import KioskCore
import KioskRuntime
import Testing
import WebKit

@Suite(.enabled(if: ProcessInfo.processInfo.environment["PLINTH_NATIVE_TESTS"] == "1"), .serialized)
@MainActor
struct NativeWatchExhibitionTests {
  private enum Failure: Error { case load }
  @Test(.timeLimit(.minutes(1)))
  func watchPhoneRequestsStopResumeAndRestartRealWebKitWhileTheOtherExhibitStays() async throws {
    guard #available(macOS 15.0, *) else { throw Failure.load }
    _ = NSApplication.shared
    let server = try FixtureServer()
    defer { server.stop() }
    try await server.start()
    let phone = NativeWebHarness()
    let target = NativeWebHarness()
    let other = NativeWebHarness()
    defer {
      phone.shutdown()
      target.shutdown()
      other.shutdown()
    }
    let origin = try #require(Origin(urlString: server.origin))
    let profile = KioskProfile(
      startURL: server.origin + "/home",
      navigation: .init(rules: [.init(id: 1, origin: origin)], allowsHTTP: true))
    var targetEvents = target.events.makeAsyncIterator()
    var otherEvents = other.events.makeAsyncIterator()
    target.runtime.send(
      .bootstrapped(profile: profile, credentialsConfigured: true, displayCount: 1), from: .root)
    other.runtime.send(
      .bootstrapped(profile: profile, credentialsConfigured: true, displayCount: 1), from: .root)
    try await finished(&targetEvents)
    try await finished(&otherEvents)
    phone.runtime.send(
      .bootstrapped(profile: nil, credentialsConfigured: false, displayCount: 1), from: .root)
    let untouchedView = try #require(other.adapter.webView)
    let untouchedGeneration = other.runtime.snapshot.exhibition.generation
    let phoneID = UUID()
    let targetID = UUID()
    let phoneIdentity = RemoteIdentity.generate()
    let targetIdentity = RemoteIdentity.generate()
    let phoneGrant = grant(phoneID, name: "Phone", identity: phoneIdentity)
    let targetGrant = grant(targetID, name: "Gallery", identity: targetIdentity)
    let phoneSession = try connect(
      phone,
      installation: RemoteInstallation(
        id: phoneID,
        approvedTargets: [targetID: targetGrant]),
      devices: [
        RemoteDevice(
          id: targetID, name: "Gallery",
          platform: .mac, updatedAt: .now, signingPublicKey: targetIdentity.signingPublicKey,
          agreementPublicKey: targetIdentity.agreementPublicKey)
      ])
    let targetSession = try connect(
      target,
      installation: RemoteInstallation(
        id: targetID,
        enabledAccountIdentifier: "fixture", approvedControllers: [phoneID: phoneGrant]),
      devices: [])
    phone.runtime.send(.watchPhoneStartRequested, from: .platform)
    let observation = try #require(phone.runtime.snapshot.root.watchPhone.operation)
    phone.runtime.send(
      .watchPhoneConnectionChanged(observation, active: true, reachable: true),
      from: .watchConnectivity)
    let selection = UUID()

    func begin(_ kind: WatchRequestKind) throws -> WatchRequest {
      let request = WatchRequest(
        selectionID: selection, targetID: targetID, kind: kind, createdAt: .now)
      phone.runtime.send(
        .watchPhoneRequestReceived(observation, receiptID: UUID(), request, receivedAt: .now),
        from: .watchConnectivity)
      let effect = try #require(
        phone.effects.last {
          if case .sendWatchRemoteCommand(_, let sent) = $0.kind { return sent.id == request.id }
          return false
        })
      phone.runtime.send(.remoteCommandCloudSaved(effect.token, request.id), from: .cloudRemote)
      let header = RemoteMessageHeader(
        kind: .command, accountIdentifier: "fixture", senderID: phoneID,
        recipientID: targetID, requestID: request.id,
        expiresAt: Int64(request.expiresAt.timeIntervalSince1970))
      target.runtime.send(
        .remoteCommandReceived(
          targetSession,
          RemoteCommandRequest(
            header: header,
            command: kind.exhibitionAction.map { .exhibition($0) } ?? .readStatus,
            authenticatedSigningPublicKey: phoneIdentity.signingPublicKey),
          receivedAt: Int64(Date().timeIntervalSince1970)), from: .cloudRemote)
      let claim = try #require(target.runtime.snapshot.root.remote.commandClaimOperation)
      var installation = try #require(target.runtime.snapshot.root.remote.installation)
      installation.processedRequestExpirations[request.id] = header.expiresAt
      target.runtime.send(
        .remoteCommandClaimed(
          claim, installation, processedAt: Int64(Date().timeIntervalSince1970)), from: .cloudRemote
      )
      return request
    }
    func finish(_ request: WatchRequest) throws {
      let effect = try #require(
        target.effects.last {
          if case .sendRemoteCommandResult(let sent, _) = $0.kind {
            return sent.header.requestID == request.id
          }
          return false
        })
      guard case .sendRemoteCommandResult(_, .succeeded(let snapshot)) = effect.kind else {
        Issue.record("Missing target completion")
        return
      }
      let now = Int64(Date().timeIntervalSince1970)
      phone.runtime.send(
        .remoteCommandResultReceived(
          phoneSession,
          RemoteCommandResult(
            header: RemoteMessageHeader(
              kind: .result, accountIdentifier: "fixture", senderID: targetID,
              recipientID: phoneID, requestID: request.id,
              expiresAt: Int64(request.expiresAt.timeIntervalSince1970)),
            outcome: .succeeded(snapshot.reported(at: now))), receivedAt: now), from: .cloudRemote)
      #expect(phone.runtime.snapshot.root.watchPhone.snapshot.progress?.phase == .processed)
      let queued = try #require(target.runtime.snapshot.root.remote.commandResultOperation)
      target.runtime.send(.remoteCommandResultQueued(queued), from: .cloudRemote)
      #expect(other.adapter.webView === untouchedView)
      #expect(other.runtime.snapshot.exhibition.generation == untouchedGeneration)
      #expect(untouchedView.url?.absoluteString == server.origin + "/home")
    }

    try finish(begin(.select))
    let stopped = try begin(.stop)
    try finish(stopped)
    #expect(target.runtime.snapshot.root.mode == .paused)
    #expect(target.adapter.webView == nil)
    let resumed = try begin(.resume)
    try await finished(&targetEvents)
    try finish(resumed)
    let current = try #require(target.adapter.webView)
    _ = try await current.evaluateJavaScript("location.href='/allowed'")
    try await finished(&targetEvents)
    #expect(current.url?.absoluteString == server.origin + "/allowed")
    let restarted = try begin(.restart)
    try await finished(&targetEvents)
    try finish(restarted)
    let reset = try #require(target.adapter.webView)
    #expect(reset !== current)
    #expect(reset.url?.absoluteString == server.origin + "/home")
    #expect(try await reset.evaluateJavaScript("document.title") as? String == "/home")
  }

  @available(macOS 15.0, *)
  private func finished(_ events: inout AsyncStream<Event>.AsyncIterator) async throws {
    while let event = await events.next(isolation: MainActor.shared) {
      if case .webFailed = event { throw Failure.load }
      if case .webFinished = event { return }
    }
    throw Failure.load
  }
  private func grant(_ id: UUID, name: String, identity: RemoteIdentity) -> RemotePeerGrant {
    RemotePeerGrant(
      id: id, name: name, accountIdentifier: "fixture", signingPublicKey: identity.signingPublicKey,
      agreementPublicKey: identity.agreementPublicKey, approvedAt: .now)
  }
  private func connect(
    _ harness: NativeWebHarness, installation: RemoteInstallation,
    devices: [RemoteDevice]
  ) throws -> OperationToken {
    harness.runtime.send(.remoteLoadRequested, from: .root)
    let load = try #require(harness.runtime.snapshot.root.remote.loadOperation)
    harness.runtime.send(.remoteLoaded(load, installation), from: .cloudRemote)
    let check = try #require(harness.runtime.snapshot.root.remote.accountOperation)
    harness.runtime.send(
      .remoteAccountChecked(
        check,
        RemoteAccountCheck(
          availability: .available("fixture"),
          installation: installation)), from: .cloudRemote)
    let session = try #require(harness.runtime.snapshot.root.remote.sessionOperation)
    harness.runtime.send(.remoteDirectoryChanged(session, "fixture", devices), from: .cloudRemote)
    harness.runtime.send(.remoteDirectoryStatusChanged(session, .ready), from: .cloudRemote)
    return session
  }
}
