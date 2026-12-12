import Foundation
import KioskCore
import Testing

struct WatchPhoneTests {
  @Test func hidingAnApprovedDeviceDoesNotRequireALocalExhibitionSetup() throws {
    var state = fixture()
    state.mode = .administration
    state.watchPhone.snapshot.targetID = first
    state.watchPhone.snapshot.selectionID = selection
    let hidden = try transition(
      state, .remoteDeviceVisibilityRequested(first, hidden: true), source: .settings, id: 50)
    try #require(hidden.reply == .accepted)
    let operation = try #require(hidden.state.remote.preferenceOperation)
    var saved = try #require(hidden.state.remote.installation)
    saved.hiddenTargetIDs.insert(first)
    let completed = try transition(
      hidden.state, .remoteConfigurationUpdated(operation, saved), source: .cloudRemote, id: 51)
    #expect(completed.state.watchPhone.snapshot.targetID == nil)
    #expect(!completed.state.watchPhone.snapshot.devices.contains { $0.id == first })
    #expect(completed.state.savedProfile == nil)
  }

  private let now = Date(timeIntervalSince1970: 1_700_000_000)
  private let selection = UUID()
  private let first = UUID()
  private let second = UUID()
  private let installationID = UUID()
  private let observation = OperationToken(owner: .watchConnectivity, operationID: 1)
  private let session = OperationToken(owner: .cloudRemote, operationID: 2)

  @Test func selectionUsesTheApprovedTargetWithoutChangingThePhoneDraft() throws {
    var state = fixture()
    state.remote.selectedDeviceID = second
    state.remote.selectedTab = .otherDevices
    state.remote.editing = RemoteEditingState(
      targetID: second,
      baseProfile: KioskProfile(
        startURL: "https://example.com/private-profile", navigation: .init(rules: [])))
    let original = state.remote
    let request = request(.select)
    let result = try receive(state, request)
    #expect(result.state.remote == original)
    #expect(result.state.watchPhone.snapshot.targetID == first)
    #expect(result.state.watchPhone.snapshot.devices.map(\.id).contains(first))
    #expect(
      result.effects.contains {
        if case .sendWatchRemoteCommand(let target, let sent) = $0.kind {
          return target.id == first && sent == request
        }
        return false
      })
    let encoded = try JSONEncoder().encode(result.state.watchPhone.snapshot)
    let wire = try #require(String(data: encoded, encoding: .utf8))
    #expect(!wire.contains("private-profile"))
    #expect(!wire.contains("account-secret"))
    #expect(!wire.contains("signingPublicKey"))
  }

  @Test func expiryDuplicateAndUnapprovedRequestsDoNotSendCommands() throws {
    let request = request(.select)
    let accepted = try receive(fixture(), request)
    let duplicate = try receive(accepted.state, request, id: 11)
    #expect(rejection(duplicate) == .duplicate)
    let expired = try receive(fixture(), request, receivedAt: now.addingTimeInterval(31))
    #expect(rejection(expired) == .expired)
    var hidden = fixture()
    hidden.remote.installation?.hiddenTargetIDs.insert(first)
    let denied = try receive(hidden, request)
    #expect(rejection(denied) == .notAuthorized)
    for result in [duplicate, expired, denied] {
      #expect(
        !result.effects.contains {
          if case .sendWatchRemoteCommand = $0.kind { return true }
          return false
        })
    }
  }

  @Test func timeoutNeverResendsAndRequiresAStatusRefreshBeforeAnotherOperation() throws {
    let reading = try receive(fixture(), request(.select))
    let ready = try complete(reading.state, mode: .exhibiting)
    let stop = try receive(ready.state, request(.stop), id: 20)
    let token = try #require(stop.state.watchPhone.commandDeadlineOperation)
    let outgoing = try #require(stop.state.watchPhone.outgoing)
    let timedOut = try transition(
      stop.state,
      .remoteCommandDeadlineReached(token, outgoing.id), source: .idleClock, id: 21, timestamp: 100)
    #expect(timedOut.state.watchPhone.snapshot.progress?.phase == .unknown)
    #expect(
      !timedOut.effects.contains {
        if case .sendWatchRemoteCommand = $0.kind { return true }
        return false
      })
    #expect(rejection(try receive(timedOut.state, request(.stop), id: 22)) == .invalidState)
    let refresh = try receive(timedOut.state, request(.refresh), id: 23)
    #expect(refresh.state.watchPhone.snapshot.progress?.phase == .requested)
  }

  @Test func selectionAndRevocationInvalidateOldResults() throws {
    let reading = try receive(fixture(), request(.select))
    let old = try #require(reading.state.watchPhone.outgoing)
    let switched = try receive(
      reading.state,
      WatchRequest(selectionID: UUID(), targetID: second, kind: .select, createdAt: now), id: 20)
    let late = try transition(
      switched.state, result(for: old, mode: .exhibiting),
      source: .cloudRemote, id: 21)
    #expect(late.state.watchPhone.snapshot.targetID == second)
    #expect(late.state.watchPhone.snapshot.status == nil)
    let revoked = try transition(
      reading.state,
      .remoteDirectoryChanged(session, "account-secret", []), source: .cloudRemote, id: 22)
    #expect(revoked.state.watchPhone.outgoing == nil)
    #expect(revoked.state.watchPhone.snapshot.devices.isEmpty)
    #expect(
      revoked.effects.contains {
        if case .cancelOperation(let token) = $0.kind {
          return token == reading.state.watchPhone.commandOperation
        }
        return false
      })
  }

  @Test(arguments: [RemoteExhibitionAction.restart, .stop, .resume])
  func onlyTheAvailableExhibitionOperationCanBeSent(action: RemoteExhibitionAction) throws {
    let reading = try receive(fixture(), request(.select))
    let ready = try complete(reading.state, mode: action == .resume ? .paused : .exhibiting)
    let kind = try #require(WatchRequestKind(rawValue: action.rawValue))
    let result = try receive(ready.state, request(kind), id: 20)
    #expect(result.state.watchPhone.snapshot.progress?.kind == kind)
    #expect(result.state.watchPhone.snapshot.progress?.phase == .requested)
    #expect(result.state.remote.selectedDeviceID == nil)
  }

  @Test func unavailableWebIsReportedAsAFaultAndNotAnExhibitingPage() throws {
    let reading = try receive(fixture(), request(.select))
    let ready = try complete(reading.state, mode: .exhibiting, phase: .unavailable)
    #expect(ready.state.watchPhone.snapshot.status?.mode == .fault)
    #expect(rejection(try receive(ready.state, request(.restart), id: 20)) == .invalidState)
  }

  private func fixture() -> RootState {
    var state = RootState()
    state.mode = .safeHold
    state.watchPhone.operation = observation
    state.watchPhone.active = true
    state.watchPhone.reachable = true
    let key = Data(repeating: 1, count: 32)
    let devices = [first, second].map {
      RemoteDevice(
        id: $0, name: $0 == first ? "Gallery" : "Lobby", platform: .mac,
        updatedAt: now, signingPublicKey: key, agreementPublicKey: key)
    }
    state.remote.installation = RemoteInstallation(
      id: installationID,
      approvedTargets:
        Dictionary(
          uniqueKeysWithValues: devices.map { device in
            (
              device.id,
              RemotePeerGrant(
                id: device.id, name: device.name,
                accountIdentifier: "account-secret", signingPublicKey: key,
                agreementPublicKey: key, approvedAt: now)
            )
          }))
    state.remote.accountIdentifier = "account-secret"
    state.remote.sessionOperation = session
    state.remote.status = .ready
    state.remote.devices = devices
    return state
  }
  private func request(_ kind: WatchRequestKind) -> WatchRequest {
    WatchRequest(selectionID: selection, targetID: first, kind: kind, createdAt: now)
  }
  private func receive(
    _ state: RootState, _ request: WatchRequest, receivedAt: Date? = nil, id: UInt64 = 10
  ) throws -> Transition<RootState> {
    try transition(
      state,
      .watchPhoneRequestReceived(
        observation, receiptID: UUID(), request,
        receivedAt: receivedAt ?? now), source: .watchConnectivity, id: id)
  }
  private func transition(
    _ state: RootState, _ event: Event, source: NodeID, id: UInt64,
    timestamp: Double = 10
  ) throws -> Transition<RootState> {
    try #require(
      handled(
        RootMediator.reduce(
          state,
          EventEnvelope(eventID: id, source: source, timestamp: timestamp, event: event))))
  }
  private func rejection(_ result: Transition<RootState>) -> RemoteCommandRejection? {
    result.effects.compactMap {
      if case .replyToWatch(_, .rejected(_, let reason)) = $0.kind { return reason }
      return nil
    }.first
  }
  private func complete(
    _ state: RootState, mode: AppMode, phase: ExhibitionPhase = .ready
  ) throws -> Transition<RootState> {
    let outgoing = try #require(state.watchPhone.outgoing)
    return try transition(
      state, result(for: outgoing, mode: mode, phase: phase),
      source: .cloudRemote, id: 12, timestamp: 11)
  }
  private func result(
    for outgoing: WatchRequest, mode: AppMode, phase: ExhibitionPhase = .ready
  ) -> Event {
    return .remoteCommandResultReceived(
      session,
      RemoteCommandResult(
        header: RemoteMessageHeader(
          kind: .result, accountIdentifier: "account-secret",
          senderID: outgoing.targetID!, recipientID: installationID,
          requestID: outgoing.id, expiresAt: Int64(outgoing.expiresAt.timeIntervalSince1970)),
        outcome: .succeeded(
          RemoteStatusSnapshot(
            reportedAt: Int64(now.timeIntervalSince1970),
            mode: mode, savedProfile: nil, activeRevision: nil, exhibitionPhase: phase))),
      receivedAt: Int64(now.timeIntervalSince1970))
  }
}
