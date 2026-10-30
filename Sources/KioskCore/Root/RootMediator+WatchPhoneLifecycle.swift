import Foundation

extension RootMediator {
  static func withWatchPhoneLifecycle(
    _ result: Mediation<RootState>, before: RootState, _ envelope: EventEnvelope
  ) -> Mediation<RootState> {
    guard case .handled(var transition) = result,
      transition.state.watchPhone.operation != nil
    else { return result }
    let token = envelope.token(owner: .watchConnectivity, epoch: transition.state.epoch)
    if let id = transition.state.watchPhone.snapshot.targetID,
      watchGrant(transition.state, targetID: id) == nil
    {
      transition.effects += cancelWatchCommand(&transition.state, token: token)
      transition.state.watchPhone.snapshot.targetID = nil
      transition.state.watchPhone.snapshot.selectionID = nil
      transition.state.watchPhone.snapshot.status = nil
      transition.state.watchPhone.snapshot.progress = nil
    }
    updateWatchPhoneSnapshot(&transition.state)
    if transition.state.watchPhone.snapshot != before.watchPhone.snapshot,
      transition.state.watchPhone.snapshot.revision == before.watchPhone.snapshot.revision
    {
      transition.state.watchPhone.snapshot.revision += 1
    }
    if transition.state.watchPhone.snapshot != before.watchPhone.snapshot
      || (!before.watchPhone.active && transition.state.watchPhone.active)
    {
      transition.effects.append(
        Effect(token, .publishWatchSnapshot(transition.state.watchPhone.snapshot)))
    }
    return .handled(transition)
  }

  static func updateWatchPhoneSnapshot(_ state: inout RootState) {
    var snapshot = state.watchPhone.snapshot
    snapshot.devices = state.remote.devices.filter { watchGrant(state, targetID: $0.id) != nil }
      .map { WatchDevice(id: $0.id, name: $0.name) }
      .sorted { $0.name == $1.name ? $0.id.uuidString < $1.id.uuidString : $0.name < $1.name }
    snapshot.cloudAvailable =
      state.remote.status == .ready && state.remote.accountOperation == nil
      && state.remote.preferenceOperation == nil && state.remote.sessionOperation != nil
    state.watchPhone.snapshot = snapshot
  }

  static func watchStatus(_ status: RemoteStatusSnapshot) -> WatchExhibitionStatus {
    let mode: WatchExhibitionMode
    switch status.mode {
    case .exhibiting:
      switch status.exhibitionPhase {
      case .unavailable: mode = .fault
      case .ready, nil: mode = .exhibiting
      default: mode = .preparing
      }
    case .paused: mode = .paused
    case .safeHold: mode = .fault
    case .administration, .terminating: mode = .stopped
    default: mode = .preparing
    }
    return WatchExhibitionStatus(
      mode: mode, reportedAt: Date(timeIntervalSince1970: Double(status.reportedAt)))
  }
}
