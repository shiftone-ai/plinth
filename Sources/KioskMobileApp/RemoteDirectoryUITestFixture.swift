#if DEBUG && os(iOS)
  import Foundation
  import KioskCore
  import KioskRuntime

  /// Isolated UI fixture activated only by a dedicated test credential service.
  @MainActor final class RemoteDirectoryUITestFixture: RemoteDirectoryPort {
    enum Failure: Error { case invalidRequest }

    private let accountIdentifier = "ui-test-account"
    private let targetID = UUID(uuidString: "00000000-0000-0000-0000-000000000060")!
    private let otherID = UUID(uuidString: "00000000-0000-0000-0000-000000000061")!
    private let includesOther: Bool
    private let includesApproval: Bool
    private let targetIdentity = RemoteIdentity.generate()
    private let sendEvent: @MainActor @Sendable (Event) -> Void
    private var installation: RemoteInstallation
    private var session: OperationToken?
    private var profile: KioskProfile
    private var mode: AppMode = .exhibiting
    private var otherMode: AppMode = .exhibiting

    init(
      includesOther: Bool = false, includesApproval: Bool = false,
      sendEvent: @escaping @MainActor @Sendable (Event) -> Void
    ) {
      self.includesOther = includesOther
      self.includesApproval = includesApproval
      self.sendEvent = sendEvent
      let identity = targetIdentity
      installation = RemoteInstallation(
        id: UUID(),
        approvedTargets: [
          targetID:
            RemotePeerGrant(
              id: targetID, name: "Gallery iPad",
              accountIdentifier: accountIdentifier,
              signingPublicKey: identity.signingPublicKey,
              agreementPublicKey: identity.agreementPublicKey,
              approvedAt: .now)
        ])
      let origin = Origin(urlString: "https://example.com")!
      profile = KioskProfile(
        startURL: "https://example.com/home",
        navigation: .init(rules: [.init(id: 1, origin: origin)]))
      if includesOther {
        installation.approvedTargets[otherID] = RemotePeerGrant(
          id: otherID, name: "Lobby Mac",
          accountIdentifier: accountIdentifier, signingPublicKey: identity.signingPublicKey,
          agreementPublicKey: identity.agreementPublicKey, approvedAt: .now)
      }
    }

    func load() throws -> RemoteInstallation { installation }
    func accountAvailability() async -> RemoteAccountAvailability {
      .available(accountIdentifier)
    }
    func checkAccount() throws -> RemoteAccountCheck {
      RemoteAccountCheck(
        availability: .available(accountIdentifier),
        installation: installation)
    }
    func start(
      accountIdentifier: String, installation: RemoteInstallation,
      session: OperationToken
    ) async {
      guard accountIdentifier == self.accountIdentifier else { return }
      self.installation = installation
      self.session = session
      await sendEvent(.remoteDirectoryChanged(session, accountIdentifier, devices))
      await sendEvent(.remoteDirectoryStatusChanged(session, .ready))
    }
    func stop(command: OperationToken?) { session = nil }
    func refresh(session: OperationToken) async {
      guard self.session == session else { return }
      await sendEvent(.remoteDirectoryChanged(session, accountIdentifier, devices))
    }
    func setEnabled(_ enabled: Bool, accountIdentifier: String) throws -> RemoteInstallation {
      guard accountIdentifier == self.accountIdentifier else { throw Failure.invalidRequest }
      installation.enabledAccountIdentifier = enabled ? accountIdentifier : nil
      return installation
    }
    func setDeviceHidden(_ id: UUID, hidden: Bool, accountIdentifier: String) throws
      -> RemoteInstallation
    {
      guard accountIdentifier == self.accountIdentifier else { throw Failure.invalidRequest }
      if hidden {
        installation.hiddenTargetIDs.insert(id)
      } else {
        installation.hiddenTargetIDs.remove(id)
      }
      return installation
    }
    func sendPairingRequest(
      target: RemoteDevice, code: String, requestID: UUID,
      accountIdentifier: String, command: OperationToken
    ) throws {
      guard includesApproval, accountIdentifier == self.accountIdentifier, let session else {
        throw Failure.invalidRequest
      }
      let now = Int64(Date().timeIntervalSince1970)
      let proposal = RemotePairingProposal(
        header: RemoteMessageHeader(
          kind: .pairingRequest,
          accountIdentifier: accountIdentifier, senderID: targetID, recipientID: installation.id,
          requestID: UUID(), expiresAt: now + 120),
        payload: RemotePairingRequestPayload(
          code: code,
          name: "Control iPhone", signingPublicKey: targetIdentity.signingPublicKey,
          agreementPublicKey: targetIdentity.agreementPublicKey))
      sendEvent(.remotePairingCloudSaved(command, requestID))
      sendEvent(.remotePairingRequestReceived(session, proposal, code: code, receivedAt: now))
    }
    func respondToPairing(
      _ proposal: RemotePairingProposal,
      approved: Bool
    ) throws -> RemoteInstallation {
      guard includesApproval else { throw Failure.invalidRequest }
      if approved {
        installation.approvedControllers[proposal.header.senderID] = RemotePeerGrant(
          id: proposal.header.senderID, name: proposal.name, accountIdentifier: accountIdentifier,
          signingPublicKey: proposal.signingPublicKey,
          agreementPublicKey: proposal.agreementPublicKey,
          approvedAt: .now)
      }
      return installation
    }
    func saveTargetGrant(
      _ grant: RemotePeerGrant,
      requestID: UUID
    ) throws -> RemoteInstallation { throw Failure.invalidRequest }
    func revokeController(
      _ id: UUID,
      accountIdentifier: String
    ) throws -> RemoteInstallation { throw Failure.invalidRequest }
    func sendCommand(
      target: RemotePeerGrant, command: RemoteCommandPayload,
      requestID: UUID, accountIdentifier: String, operation: OperationToken
    ) async throws {
      try await sendFixtureCommand(
        target: target, command: command, requestID: requestID,
        accountIdentifier: accountIdentifier, operation: operation)
    }
    func sendImmediateCommand(
      target: RemotePeerGrant, command: RemoteCommandPayload,
      requestID: UUID, expiresAt: Date, operation: OperationToken
    ) async throws {
      guard expiresAt > Date() else { throw Failure.invalidRequest }
      try await sendFixtureCommand(
        target: target, command: command, requestID: requestID,
        accountIdentifier: target.accountIdentifier, operation: operation)
    }
    private func sendFixtureCommand(
      target: RemotePeerGrant, command: RemoteCommandPayload,
      requestID: UUID, accountIdentifier: String, operation: OperationToken
    ) async throws {
      guard installation.approvedTargets[target.id] == target,
        accountIdentifier == self.accountIdentifier,
        let session
      else { throw Failure.invalidRequest }
      await sendEvent(.remoteCommandCloudSaved(operation, requestID))
      let outcome: RemoteCommandOutcome
      switch command {
      case .readStatus:
        outcome = .succeeded(snapshot(for: target.id))
      case .saveProfile(let patch):
        if patch.baseRevision == profile.revision,
          let saved = patch.apply(to: profile), saved.validationIssues.isEmpty
        {
          profile = saved
          outcome = .succeeded(snapshot(for: target.id))
        } else {
          outcome = .rejected(.invalidProfile)
        }
      case .exhibition(let action):
        var selectedMode = target.id == targetID ? mode : otherMode
        switch action {
        case .stop: selectedMode = .paused
        case .start, .restart, .resume: selectedMode = .exhibiting
        }
        if target.id == targetID { mode = selectedMode } else { otherMode = selectedMode }
        outcome = .succeeded(snapshot(for: target.id))
      }
      let now = Int64(Date().timeIntervalSince1970)
      let header = RemoteMessageHeader(
        kind: .result,
        accountIdentifier: accountIdentifier, senderID: target.id,
        recipientID: installation.id, requestID: requestID,
        expiresAt: now + 120)
      if case .saveProfile = command,
        case .succeeded = outcome
      {
        await sendEvent(
          .remoteCommandResultReceived(
            session,
            RemoteCommandResult(header: header, outcome: .accepted), receivedAt: now))
        try? await Task.sleep(for: .seconds(6))
      }
      await sendEvent(
        .remoteCommandResultReceived(
          session,
          RemoteCommandResult(header: header, outcome: outcome), receivedAt: now))
    }
    func claimCommand(_ request: RemoteCommandRequest) throws -> RemoteInstallation {
      throw Failure.invalidRequest
    }
    func sendResult(
      for request: RemoteCommandRequest,
      outcome: RemoteCommandOutcome
    ) throws { throw Failure.invalidRequest }

    private var device: RemoteDevice {
      RemoteDevice(
        id: targetID, name: "Gallery iPad", platform: .ipad,
        updatedAt: .now, signingPublicKey: targetIdentity.signingPublicKey,
        agreementPublicKey: targetIdentity.agreementPublicKey)
    }
    private var devices: [RemoteDevice] {
      [device]
        + (includesOther
          ? [
            RemoteDevice(
              id: otherID, name: "Lobby Mac", platform: .mac,
              updatedAt: .now, signingPublicKey: targetIdentity.signingPublicKey,
              agreementPublicKey: targetIdentity.agreementPublicKey)
          ] : [])
    }
    private func snapshot(for id: UUID) -> RemoteStatusSnapshot {
      RemoteStatusSnapshot(
        reportedAt: Int64(Date().timeIntervalSince1970),
        mode: id == targetID ? mode : otherMode, savedProfile: profile,
        activeRevision: profile.revision,
        mobileDisplays: MobileDisplayAvailability(
          deviceAvailable: true,
          externalAvailable: false))
    }
  }
#endif
