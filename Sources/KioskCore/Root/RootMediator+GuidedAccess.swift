extension RootMediator {
  static func reduceGuidedAccess(
    _ state: RootState, _ envelope: EventEnvelope
  ) -> Mediation<RootState> {
    guard envelope.source == .platform,
      case .guidedAccessStatusChanged(let enabled) = envelope.event
    else { return .reject(state, .wrongSource) }
    var next = state
    next.guidedAccessEnabled = enabled
    if !enabled, let profile = state.activeProfile,
      profile.exhibitionDestination == .externalDisplay,
      profile.externalInputMode == .deviceTrackpad,
      [.enteringKiosk, .exhibiting, .unlocking].contains(state.mode)
    {
      next.externalControlStopReason = .guidedAccessEnded
      return hold(next, token: envelope.token(owner: .root, epoch: state.epoch))
    }
    return .handled(.init(next))
  }
}
