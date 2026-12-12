import Foundation

extension RootMediator {
  static func withSharedURLLifecycle(
    _ result: Mediation<RootState>, before: RootState, _ envelope: EventEnvelope
  ) -> Mediation<RootState> {
    guard case .handled(var transition) = result,
      transition.state.sharedURL.request != nil
    else { return result }
    if case .rejected = transition.reply { return result }
    let invalidate: Bool
    switch envelope.event {
    case .unlockCancelled, .unlockDeadlineReached, .applicationDeactivated,
      .mobileLastSceneDisconnected, .systemWillSleep:
      invalidate =
        before.mode == .unlocking
        && ![.unlocking, .leavingKiosk].contains(transition.state.mode)
    case .startExhibitionRequested, .terminateRequested:
      invalidate = true
    case .remoteDeviceSelected(let selected):
      if case .otherDevice(let target) = before.sharedURL.target {
        invalidate = selected != target
      } else {
        invalidate = false
      }
    case .remoteTabSelected(.thisDevice):
      if case .otherDevice = before.sharedURL.target {
        invalidate = true
      } else {
        invalidate = false
      }
    default:
      if case .otherDevice(let id) = before.sharedURL.target {
        invalidate = !sharedURLRemoteAuthorized(transition.state, id: id)
      } else {
        invalidate = false
      }
    }
    guard invalidate else { return result }
    let token = envelope.token(owner: .sharedURLInbox, epoch: transition.state.epoch)
    transition.effects += clearSharedURL(&transition.state, token: token)
    if case .otherDevice(let id) = before.sharedURL.target,
      !sharedURLRemoteAuthorized(transition.state, id: id)
    {
      transition.state.sharedURL.failure = .accessChanged
    }
    return .handled(transition)
  }

  static func sharedURLRemoteAuthorized(_ state: RootState, id: UUID) -> Bool {
    guard state.remote.installation?.hiddenTargetIDs.contains(id) != true,
      let target = state.remote.devices.first(where: { $0.id == id }),
      let grant = state.remote.installation?.approvedTargets[id]
    else { return false }
    return grant.accountIdentifier == state.remote.accountIdentifier
      && grant.signingPublicKey == target.signingPublicKey
      && grant.agreementPublicKey == target.agreementPublicKey
      && state.remote.sessionOperation != nil
  }
}
