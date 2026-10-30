import Foundation
import KioskCore
import KioskRuntime
import Testing

@MainActor
struct WatchCommandRuntimeTests {
  @Test func watchCommandsReachOnlyTheSelectedRootAndWaitForItsCompletion() throws {
    let phone = RuntimeFixture()
    let gallery = RuntimeFixture()
    let lobby = RuntimeFixture()
    defer {
      phone.runtime.stop()
      gallery.runtime.stop()
      lobby.runtime.stop()
    }
    phone.runtime.send(
      .bootstrapped(profile: nil, credentialsConfigured: false, displayCount: 1), from: .root)
    try gallery.startExhibiting()
    try lobby.startExhibiting()
    let lobbyBefore = lobby.runtime.snapshot
    let phoneID = UUID()
    let targetID = UUID()
    let phoneIdentity = RemoteIdentity.generate()
    let targetIdentity = RemoteIdentity.generate()
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let targetGrant = RemotePeerGrant(
      id: targetID, name: "Gallery", accountIdentifier: "fixture",
      signingPublicKey: targetIdentity.signingPublicKey,
      agreementPublicKey: targetIdentity.agreementPublicKey,
      approvedAt: now)
    let phoneGrant = RemotePeerGrant(
      id: phoneID, name: "Phone", accountIdentifier: "fixture",
      signingPublicKey: phoneIdentity.signingPublicKey,
      agreementPublicKey: phoneIdentity.agreementPublicKey,
      approvedAt: now)
    let phoneSession = try connect(
      phone,
      installation: RemoteInstallation(
        id: phoneID,
        approvedTargets: [targetID: targetGrant]),
      devices: [
        RemoteDevice(
          id: targetID, name: "Gallery",
          platform: .mac, updatedAt: now, signingPublicKey: targetIdentity.signingPublicKey,
          agreementPublicKey: targetIdentity.agreementPublicKey)
      ])
    let targetSession = try connect(
      gallery,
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
        selectionID: selection, targetID: targetID, kind: kind, createdAt: now)
      phone.runtime.send(
        .watchPhoneRequestReceived(observation, receiptID: UUID(), request, receivedAt: now),
        from: .watchConnectivity)
      let command = try #require(
        phone.port.effects.last {
          if case .sendWatchRemoteCommand(_, let sent) = $0.kind { return sent.id == request.id }
          return false
        })
      #expect(phone.runtime.snapshot.root.watchPhone.snapshot.progress?.phase == .requested)
      #expect(
        phone.port.effects.contains {
          if case .scheduleRemoteCommandDeadline(_, let id) = $0.kind { return id == request.id }
          return false
        })
      phone.port.deliver(.remoteCommandCloudSaved(command.token, request.id), source: .cloudRemote)
      #expect(phone.runtime.snapshot.root.watchPhone.snapshot.progress?.phase == .sent)
      let header = RemoteMessageHeader(
        kind: .command, accountIdentifier: "fixture", senderID: phoneID,
        recipientID: targetID, requestID: request.id,
        expiresAt: Int64(request.expiresAt.timeIntervalSince1970))
      let payload = kind.exhibitionAction.map { RemoteCommandPayload.exhibition($0) } ?? .readStatus
      gallery.port.deliver(
        .remoteCommandReceived(
          targetSession,
          RemoteCommandRequest(
            header: header,
            command: payload, authenticatedSigningPublicKey: phoneIdentity.signingPublicKey),
          receivedAt: Int64(now.timeIntervalSince1970)), source: .cloudRemote)
      let claim = try #require(gallery.runtime.snapshot.root.remote.commandClaimOperation)
      var installation = try #require(gallery.runtime.snapshot.root.remote.installation)
      installation.processedRequestExpirations[request.id] = header.expiresAt
      gallery.port.deliver(
        .remoteCommandClaimed(
          claim, installation,
          processedAt: Int64(now.timeIntervalSince1970)), source: .cloudRemote)
      return request
    }
    func finish(_ request: WatchRequest) throws {
      let result = try #require(
        gallery.port.effects.last {
          if case .sendRemoteCommandResult(let command, _) = $0.kind {
            return command.header.requestID == request.id
          }
          return false
        })
      guard case .sendRemoteCommandResult(_, .succeeded(let snapshot)) = result.kind else {
        Issue.record("Target has not completed the operation")
        return
      }
      let header = RemoteMessageHeader(
        kind: .result, accountIdentifier: "fixture", senderID: targetID,
        recipientID: phoneID, requestID: request.id,
        expiresAt: Int64(request.expiresAt.timeIntervalSince1970))
      phone.port.deliver(
        .remoteCommandResultReceived(
          phoneSession,
          RemoteCommandResult(
            header: header,
            outcome: .succeeded(snapshot.reported(at: Int64(now.timeIntervalSince1970)))),
          receivedAt: Int64(now.timeIntervalSince1970)), source: .cloudRemote)
      #expect(phone.runtime.snapshot.root.watchPhone.snapshot.progress?.phase == .processed)
      let queued = try #require(gallery.runtime.snapshot.root.remote.commandResultOperation)
      gallery.port.deliver(.remoteCommandResultQueued(queued), source: .cloudRemote)
      #expect(lobby.runtime.snapshot == lobbyBefore)
    }

    try finish(begin(.select))
    let stopping = try begin(.stop)
    #expect(gallery.runtime.snapshot.root.mode == .leavingKiosk)
    #expect(phone.runtime.snapshot.root.watchPhone.snapshot.progress?.phase == .sent)
    gallery.port.deliver(.exhibitionStopped, source: .exhibition)
    try finish(stopping)
    #expect(phone.runtime.snapshot.root.watchPhone.snapshot.status?.mode == .paused)

    let resuming = try begin(.resume)
    let release = try #require(gallery.runtime.snapshot.root.presentationOperation)
    gallery.port.deliver(.presentationReleased(release), source: .platform)
    let apply = try #require(gallery.runtime.snapshot.root.presentationOperation)
    gallery.port.deliver(.presentationApplied(apply), source: .platform)
    gallery.port.deliver(.exhibitionReady, source: .exhibition)
    try finish(resuming)

    var saved = try #require(gallery.runtime.snapshot.root.savedProfile)
    saved.revision += 1
    saved.items[0].content = "https://example.com/new-exhibit"
    gallery.runtime.send(.profileCommitRequested(saved), from: .administration)
    let save = try #require(gallery.runtime.snapshot.root.saveOperation)
    gallery.port.deliver(.profileSaved(save, saved), source: .profileRepository)
    #expect(gallery.runtime.snapshot.root.activeProfile != saved)
    let restarting = try begin(.restart)
    gallery.port.deliver(.exhibitionStopped, source: .exhibition)
    let restartRelease = try #require(gallery.runtime.snapshot.root.presentationOperation)
    gallery.port.deliver(.presentationReleased(restartRelease), source: .platform)
    let restartApply = try #require(gallery.runtime.snapshot.root.presentationOperation)
    gallery.port.deliver(.presentationApplied(restartApply), source: .platform)
    gallery.port.deliver(.exhibitionReady, source: .exhibition)
    try finish(restarting)
    #expect(gallery.runtime.snapshot.root.activeProfile == saved)
    #expect(phone.runtime.snapshot.root.remote.selectedDeviceID == nil)
    #expect(phone.runtime.snapshot.root.savedProfile == nil)
  }

  private func connect(
    _ fixture: RuntimeFixture, installation: RemoteInstallation,
    devices: [RemoteDevice]
  ) throws -> OperationToken {
    fixture.runtime.send(.remoteLoadRequested, from: .root)
    let load = try #require(fixture.runtime.snapshot.root.remote.loadOperation)
    fixture.port.deliver(.remoteLoaded(load, installation), source: .cloudRemote)
    let check = try #require(fixture.runtime.snapshot.root.remote.accountOperation)
    fixture.port.deliver(
      .remoteAccountChecked(
        check,
        RemoteAccountCheck(
          availability: .available("fixture"), installation: installation)), source: .cloudRemote)
    let session = try #require(fixture.runtime.snapshot.root.remote.sessionOperation)
    fixture.port.deliver(.remoteDirectoryChanged(session, "fixture", devices), source: .cloudRemote)
    fixture.port.deliver(.remoteDirectoryStatusChanged(session, .ready), source: .cloudRemote)
    return session
  }
}
