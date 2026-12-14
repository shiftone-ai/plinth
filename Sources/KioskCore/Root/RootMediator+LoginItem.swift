public enum LoginItemAction: Equatable, Sendable {
  case readStatus
  case setEnabled(Bool)
}

public enum LoginItemStatus: String, Codable, Sendable {
  case enabled, requiresApproval, notRegistered, unavailable
}

extension RootMediator {
  static func reduceLoginItem(_ state: RootState, _ envelope: EventEnvelope) -> Mediation<RootState>
  {
    guard envelope.source == .platform else { return .reject(state, .wrongSource) }
    var next = state
    switch envelope.event {
    case .loginItemStatusRequested:
      guard state.mobileDisplays == nil, state.loginItemOperation == nil else {
        return .reject(state, .invalidState)
      }
      let token = envelope.token(owner: .platform, epoch: state.epoch)
      next.loginItemOperation = token
      return .handled(.init(next, effects: [Effect(token, .loginItem(.readStatus))]))
    case .loginItemResolved(let token, let status):
      guard state.loginItemOperation == token else { return .reject(state, .staleOperation) }
      next.loginItemOperation = nil
      next.loginItemStatus = status
      return .handled(.init(next))
    default: return .bubble
    }
  }

  static func updateLoginItem(
    _ state: inout RootState, previous: KioskProfile?, profile: KioskProfile, token: OperationToken
  ) -> [Effect] {
    guard state.mobileDisplays == nil,
      profile.launchesAtLogin != (previous?.launchesAtLogin ?? false)
    else { return [] }
    state.loginItemOperation = token
    return [Effect(token, .loginItem(.setEnabled(profile.launchesAtLogin)))]
  }
}
