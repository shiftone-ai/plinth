import Foundation

extension RootMediator {
  static func reduceWatchCommandTransport(
    _ state: RootState, _ envelope: EventEnvelope
  ) -> Mediation<RootState> {
    guard let outgoing = state.watchPhone.outgoing else { return .bubble }
    var next = state
    switch envelope.event {
    case .remoteCommandCloudSaved(let completed, let id):
      guard state.watchPhone.commandOperation == completed, outgoing.id == id else {
        return .bubble
      }
      guard envelope.source == .cloudRemote,
        state.watchPhone.snapshot.progress?.phase == .requested
      else { return .reject(state, .staleOperation) }
      next.watchPhone.snapshot.progress?.phase = .sent
    case .remoteCommandCloudFailed(let completed, let id):
      guard state.watchPhone.commandOperation == completed, outgoing.id == id else {
        return .bubble
      }
      guard envelope.source == .cloudRemote else { return .reject(state, .wrongSource) }
      // A network failure can arrive after the service saved the record. Never resend it.
      next.watchPhone.snapshot.progress?.phase = .unknown
      next.watchPhone.commandDeadlineOperation = nil
    case .remoteCommandResultReceived(let session, let result, let receivedAt):
      guard result.header.requestID == outgoing.id else { return .bubble }
      guard envelope.source == .cloudRemote,
        state.watchPhone.directorySession == session,
        state.remote.sessionOperation == session,
        state.watchPhone.accountIdentifier == state.remote.accountIdentifier,
        result.header.kind == .result,
        result.header.accountIdentifier == state.watchPhone.accountIdentifier,
        result.header.senderID == outgoing.targetID,
        result.header.recipientID == state.remote.installation?.id,
        state.watchPhone.snapshot.selectionID == outgoing.selectionID,
        state.watchPhone.snapshot.targetID == outgoing.targetID,
        outgoing.targetID.flatMap({ watchGrant(state, targetID: $0) }) != nil,
        receivedAt < result.header.expiresAt,
        envelope.timestamp < (state.watchPhone.commandDeadline ?? 0),
        state.watchPhone.snapshot.progress?.pending == true
      else { return .reject(state, .staleOperation) }
      switch result.outcome {
      case .accepted:
        if [.requested, .sent].contains(state.watchPhone.snapshot.progress?.phase ?? .unknown) {
          next.watchPhone.snapshot.progress?.phase = .accepted
        }
      case .stateChanged(let snapshot):
        next.watchPhone.snapshot.status = watchStatus(snapshot)
        next.watchPhone.snapshot.progress?.phase = .applying
      case .succeeded(let snapshot):
        next.watchPhone.snapshot.status = watchStatus(snapshot)
        next.watchPhone.snapshot.progress?.phase = .processed
        next.watchPhone.commandDeadlineOperation = nil
      case .rejected(let reason):
        next.watchPhone.snapshot.progress?.phase = .rejected
        next.watchPhone.snapshot.progress?.rejection = reason
        next.watchPhone.commandDeadlineOperation = nil
      }
    case .remoteCommandDeadlineReached(let completed, let id):
      guard state.watchPhone.commandDeadlineOperation == completed, outgoing.id == id else {
        return .bubble
      }
      guard envelope.source == .idleClock else { return .reject(state, .wrongSource) }
      if let deadline = state.watchPhone.commandDeadline, envelope.timestamp < deadline {
        return .handled(
          .init(
            state,
            effects: [
              Effect(
                completed,
                .scheduleRemoteCommandDeadline(deadline, requestID: outgoing.id))
            ]))
      }
      next.watchPhone.snapshot.progress?.phase = .unknown
      next.watchPhone.commandDeadlineOperation = nil
    default: return .bubble
    }
    return .handled(.init(next))
  }
}
