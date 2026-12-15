public enum ForegroundRecovery {
  public static let lossLimit = 10
  public static let window: Double = 3
}

extension RootMediator {
  static func applicationDeactivated(
    _ state: RootState, _ envelope: EventEnvelope, token: OperationToken
  ) -> Mediation<RootState> {
    guard envelope.source == .platform else { return .reject(state, .wrongSource) }
    if recoversForeground(state) || state.canReactivateForMacDisplayLoss {
      return recoverForeground(state, envelope, token: token)
    }
    var next = state
    if state.mobileDisplays != nil { next.mobileForeground = false }
    let interruptedExhibition =
      !state.administratorSession
      && (state.mode == .exhibiting || state.mode == .enteringKiosk
        || state.foregroundResume != .none)
    return hold(
      next, token: token,
      resumeOnActivation: state.mobileDisplays != nil && interruptedExhibition,
      resumeFromShortcut: interruptedExhibition)
  }

  private static func recoversForeground(_ state: RootState) -> Bool {
    state.mobileDisplays == nil && !state.administratorSession
      && [.enteringKiosk, .exhibiting].contains(state.mode)
      && state.activeProfile?.returnsToFront == true
  }

  private static func recoverForeground(
    _ state: RootState, _ envelope: EventEnvelope, token: OperationToken
  ) -> Mediation<RootState> {
    var next = state
    next.foregroundLosses =
      state.foregroundLosses.filter { envelope.timestamp - $0 < ForegroundRecovery.window }
      + [envelope.timestamp]
    guard next.foregroundLosses.count >= ForegroundRecovery.lossLimit else {
      return .handled(.init(next, effects: [Effect(token, .reactivateApplication)]))
    }
    next.foregroundLosses = []
    next.exhibitionStopReason = .foregroundRepeatedlyLost
    return hold(next, token: token, resumeFromShortcut: true)
  }
}
