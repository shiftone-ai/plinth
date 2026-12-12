import Foundation

extension RootMediator {
  static func reduceWatchPhone(
    _ state: RootState, _ envelope: EventEnvelope
  ) -> Mediation<RootState> {
    var next = state
    let token = envelope.token(owner: .watchConnectivity, epoch: state.epoch)
    switch envelope.event {
    case .watchPhoneStartRequested:
      guard envelope.source == .platform, state.watchPhone.operation == nil else {
        return .reject(state, .invalidState)
      }
      next.watchPhone.operation = token
      return .handled(.init(next, effects: [Effect(token, .observeWatchConnectivity)]))
    case .watchPhoneConnectionChanged(let completed, let active, let reachable):
      guard envelope.source == .watchConnectivity, state.watchPhone.operation == completed else {
        return .reject(state, .staleOperation)
      }
      next.watchPhone.active = active
      next.watchPhone.reachable = reachable
      return .handled(.init(next))
    case .watchPhoneRequestReceived(let completed, let receipt, let request, let receivedAt):
      guard envelope.source == .watchConnectivity, state.watchPhone.operation == completed,
        state.watchPhone.active
      else { return .reject(state, .staleOperation) }
      return receiveWatchRequest(
        next, request, receivedAt: receivedAt, receipt: receipt, envelope: envelope)
    default: return reduceWatchCommandTransport(state, envelope)
    }
  }

  private static func receiveWatchRequest(
    _ state: RootState, _ request: WatchRequest, receivedAt: Date,
    receipt: UUID, envelope: EventEnvelope
  ) -> Mediation<RootState> {
    var next = state
    let token = envelope.token(owner: .watchConnectivity, epoch: state.epoch)
    func rejected(_ reason: RemoteCommandRejection) -> Mediation<RootState> {
      .handled(
        .init(
          state,
          effects: [
            Effect(
              token,
              .replyToWatch(receiptID: receipt, .rejected(requestID: request.id, reason: reason)))
          ]))
    }
    guard request.isCurrent(at: receivedAt) else { return rejected(.expired) }
    next.watchPhone.seenRequests = state.watchPhone.seenRequests.filter { $0.value > receivedAt }
    guard next.watchPhone.seenRequests[request.id] == nil else { return rejected(.duplicate) }
    guard next.watchPhone.seenRequests.count < 512 else { return rejected(.busy) }
    next.watchPhone.seenRequests[request.id] = request.expiresAt
    var effects: [Effect] = []
    if request.kind == .select {
      if let target = request.targetID, watchGrant(state, targetID: target) == nil {
        return rejected(.notAuthorized)
      }
      effects += cancelWatchCommand(&next, token: token)
      next.watchPhone.snapshot.selectionID = request.selectionID
      next.watchPhone.snapshot.targetID = request.targetID
      next.watchPhone.snapshot.status = nil
      next.watchPhone.snapshot.progress = nil
    } else {
      guard request.targetID == state.watchPhone.snapshot.targetID,
        request.selectionID == state.watchPhone.snapshot.selectionID
      else { return rejected(.invalidState) }
      guard state.watchPhone.snapshot.progress?.pending != true else { return rejected(.busy) }
    }
    if let target = request.targetID {
      guard let grant = watchGrant(next, targetID: target) else { return rejected(.notAuthorized) }
      if next.remote.status == .ready, next.remote.accountOperation == nil,
        next.remote.preferenceOperation == nil
      {
        if let action = request.kind.exhibitionAction {
          guard let status = next.watchPhone.snapshot.status, status.isCurrent(at: receivedAt),
            next.watchPhone.snapshot.progress?.phase == .processed,
            action == .resume ? status.mode == .paused : status.mode == .exhibiting
          else { return rejected(.invalidState) }
        }
        let command = envelope.token(owner: .cloudRemote, epoch: state.epoch)
        let deadline = envelope.token(owner: .idleClock, epoch: state.epoch)
        next.watchPhone.outgoing = request
        next.watchPhone.accountIdentifier = grant.accountIdentifier
        next.watchPhone.directorySession = next.remote.sessionOperation
        next.watchPhone.commandOperation = command
        next.watchPhone.commandDeadlineOperation = deadline
        next.watchPhone.commandDeadline =
          envelope.timestamp + request.expiresAt.timeIntervalSince(receivedAt)
        next.watchPhone.snapshot.progress = WatchCommandProgress(
          requestID: request.id, kind: request.kind, phase: .requested)
        effects += [
          Effect(command, .sendWatchRemoteCommand(target: grant, request)),
          Effect(
            deadline,
            .scheduleRemoteCommandDeadline(
              next.watchPhone.commandDeadline ?? envelope.timestamp, requestID: request.id)),
        ]
      } else if request.kind.exhibitionAction != nil {
        return rejected(.invalidState)
      }
    } else if request.kind.exhibitionAction != nil {
      return rejected(.invalidState)
    }
    updateWatchPhoneSnapshot(&next)
    next.watchPhone.snapshot.revision += 1
    effects.append(
      Effect(
        token,
        .replyToWatch(
          receiptID: receipt, .accepted(requestID: request.id, snapshot: next.watchPhone.snapshot)))
    )
    return .handled(.init(next, effects: effects))
  }

  static func watchGrant(_ state: RootState, targetID: UUID) -> RemotePeerGrant? {
    guard state.remote.accountOperation == nil,
      state.remote.sessionOperation != nil,
      state.remote.installation?.hiddenTargetIDs.contains(targetID) == false,
      let device = state.remote.devices.first(where: { $0.id == targetID }),
      let grant = state.remote.installation?.approvedTargets[targetID],
      grant.accountIdentifier == state.remote.accountIdentifier,
      grant.signingPublicKey == device.signingPublicKey,
      grant.agreementPublicKey == device.agreementPublicKey
    else { return nil }
    return grant
  }

  static func cancelWatchCommand(_ state: inout RootState, token: OperationToken) -> [Effect] {
    let effects = [state.watchPhone.commandOperation, state.watchPhone.commandDeadlineOperation]
      .compactMap { $0.map { Effect(token, .cancelOperation($0)) } }
    state.watchPhone.commandOperation = nil
    state.watchPhone.commandDeadlineOperation = nil
    state.watchPhone.commandDeadline = nil
    state.watchPhone.outgoing = nil
    state.watchPhone.accountIdentifier = nil
    state.watchPhone.directorySession = nil
    return effects
  }
}
