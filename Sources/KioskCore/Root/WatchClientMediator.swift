import Foundation

public enum WatchClientMediator {
  public static func reduce(
    _ state: WatchClientState, _ event: WatchClientEvent, now: Date, sequence: UInt64
  ) -> WatchClientTransition {
    var next = state
    next.now = now
    let token = OperationToken(owner: .watchConnectivity, operationID: sequence)
    switch event {
    case .start:
      guard state.observation == nil else { return .init(next) }
      next.observation = token
      return .init(next, effects: [.init(token, .observe)])
    case .activeChanged(let active):
      next.active = active
      next.review = nil
      var effects: [WatchClientEffect] = []
      if let tick = state.tickOperation { effects.append(.init(token, .cancel(tick))) }
      next.tickOperation = nil
      if active {
        let tick = OperationToken(owner: .idleClock, operationID: sequence)
        next.tickOperation = tick
        effects.append(.init(tick, .tick(now.addingTimeInterval(15))))
        if next.canRefresh {
          let refreshing = send(next, kind: .select, now: now, token: token)
          return .init(refreshing.state, effects: effects + refreshing.effects)
        }
      }
      return .init(next, effects: effects)
    case .connectionChanged(let completed, let active, let reachable):
      guard state.observation == completed else { return .init(state) }
      next.connectionActive = active
      next.reachable = reachable
      if !reachable {
        next.review = nil
        return .init(next)
      }
      if !state.reachable || !state.connectionActive, next.active, next.pendingRequest == nil {
        return send(next, kind: .select, now: now, token: token)
      }
      return .init(next)
    case .selected(let id):
      guard state.selectedID != nil || state.pendingRequest == nil else { return .init(next) }
      guard id == nil || state.snapshot?.devices.contains(where: { $0.id == id }) == true else {
        return .init(next)
      }
      var effects = cancelRequest(&next, token: token)
      next.selectedID = id
      next.selectionID = UUID()
      next.review = nil
      next.failure = nil
      if next.active && next.reachable && next.connectionActive {
        let selecting = send(next, kind: .select, now: now, token: token)
        effects += selecting.effects
        return .init(selecting.state, effects: effects)
      }
      next.failure = .phoneUnavailable
      return .init(next, effects: effects)
    case .refresh:
      guard next.canRefresh else { return .init(next) }
      return send(next, kind: .select, now: now, token: token)
    case .review(let kind):
      guard [.restart, .stop].contains(kind), next.canPerform(kind) else { return .init(next) }
      next.review = kind
      return .init(next)
    case .cancelReview:
      next.review = nil
      return .init(next)
    case .perform(let kind):
      guard next.canPerform(kind), kind == .resume || state.review == kind else {
        return .init(next)
      }
      next.review = nil
      return send(next, kind: kind, now: now, token: token)
    default: return receive(next, event, now: now, token: token)
    }
  }

  private static func send(
    _ state: WatchClientState, kind: WatchRequestKind, now: Date, token: OperationToken
  ) -> WatchClientTransition {
    var next = state
    let request = WatchRequest(
      selectionID: state.selectionID, targetID: state.selectedID,
      kind: kind, createdAt: now)
    next.pendingRequest = request
    next.requestOperation = token
    next.deadlineOperation = token
    next.failure = nil
    return .init(
      next,
      effects: [
        .init(token, .send(request)),
        .init(token, .deadline(request.expiresAt, requestID: request.id)),
      ])
  }

  private static func cancelRequest(
    _ state: inout WatchClientState, token: OperationToken
  ) -> [WatchClientEffect] {
    let effects = Set([state.requestOperation, state.deadlineOperation].compactMap { $0 })
      .map { WatchClientEffect(token, .cancel($0)) }
    state.pendingRequest = nil
    state.requestOperation = nil
    state.deadlineOperation = nil
    return effects
  }

  private static func receive(
    _ state: WatchClientState, _ event: WatchClientEvent, now: Date, token: OperationToken
  ) -> WatchClientTransition {
    var next = state
    switch event {
    case .reply(let completed, let id, let reply):
      guard state.requestOperation == completed, state.pendingRequest?.id == id,
        state.pendingRequest?.selectionID == state.selectionID,
        state.pendingRequest?.isCurrent(at: now) == true
      else { return .init(state) }
      switch reply {
      case .accepted(let requestID, let snapshot) where requestID == id:
        acceptSnapshot(&next, snapshot, fromReply: true)
        next.requestOperation = nil
        if next.selectedProgress?.requestID == id, next.selectedProgress?.pending == true {
          return .init(next)
        }
      case .rejected(let requestID, let reason) where requestID == id:
        next.failure = .rejected(reason)
      default: next.failure = .phoneUnavailable
      }
      let effects = cancelRequest(&next, token: token)
      return .init(next, effects: effects)
    case .context(let completed, let snapshot):
      guard state.observation == completed else { return .init(state) }
      acceptSnapshot(&next, snapshot, fromReply: false)
      if let request = next.pendingRequest,
        next.selectedProgress?.requestID == request.id, next.selectedProgress?.pending == false
      {
        let effects = cancelRequest(&next, token: token)
        return .init(next, effects: effects)
      }
      return .init(next)
    case .sendFailed(let completed, let id):
      guard state.requestOperation == completed, state.pendingRequest?.id == id else {
        return .init(state)
      }
      let operation = state.pendingRequest?.kind.exhibitionAction != nil
      let effects = cancelRequest(&next, token: token)
      next.failure = operation ? .resultUnknown : .phoneUnavailable
      return .init(next, effects: effects)
    case .deadline(let completed, let id):
      guard state.deadlineOperation == completed, let request = state.pendingRequest,
        request.id == id
      else { return .init(state) }
      if now < request.expiresAt {
        return .init(
          next,
          effects: [
            .init(
              completed,
              .deadline(request.expiresAt, requestID: id))
          ])
      }
      let effects = cancelRequest(&next, token: token)
      next.failure = request.kind.exhibitionAction == nil ? .phoneUnavailable : .resultUnknown
      return .init(next, effects: effects)
    case .tick(let completed):
      guard state.tickOperation == completed, state.active else { return .init(state) }
      let tick = OperationToken(owner: .idleClock, operationID: token.operationID)
      next.tickOperation = tick
      return .init(next, effects: [.init(tick, .tick(now.addingTimeInterval(15)))])
    default: return .init(next)
    }
  }

  private static func acceptSnapshot(
    _ state: inout WatchClientState, _ snapshot: WatchPhoneSnapshot, fromReply: Bool
  ) {
    if let previous = state.snapshot {
      guard previous.sessionID == snapshot.sessionID || fromReply else { return }
      if previous.sessionID == snapshot.sessionID, snapshot.revision < previous.revision { return }
    }
    state.snapshot = snapshot
    if let selected = state.selectedID, !snapshot.devices.contains(where: { $0.id == selected }) {
      state.review = nil
      if snapshot.cloudAvailable {
        state.selectedID = nil
        state.selectionID = UUID()
      }
    }
  }
}
