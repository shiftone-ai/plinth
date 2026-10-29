import Foundation

extension RootMediator {
  static func reduceSharedURL(
    _ state: RootState, _ envelope: EventEnvelope, context: ReadonlyContext
  ) -> Mediation<RootState> {
    var next = state
    let token = envelope.token(owner: .sharedURLInbox, epoch: state.epoch)
    switch envelope.event {
    case .sharedURLInputRejected(let failure):
      guard envelope.source == .platform else { return .reject(state, .wrongSource) }
      let effects = clearSharedURL(&next, token: token)
      next.sharedURL.failure = .input(failure)
      return .handled(.init(next, effects: effects))
    case .sharedURLReadRequested:
      guard [.root, .platform].contains(envelope.source), state.sharedURL.operation == nil,
        state.sharedURL.request == nil, state.sharedURL.cleanupIDs.isEmpty
      else { return .reject(state, .invalidState) }
      next.sharedURL.operation = token
      next.sharedURL.operationKind = .read
      return .handled(.init(next, reply: .accepted, effects: [Effect(token, .readSharedURL)]))

    case .sharedURLInputRequested(let urls, let date):
      guard envelope.source == .platform, state.sharedURL.operation == nil else {
        return .reject(state, .invalidState)
      }
      do {
        let request = try SharedURLRequest(urls: urls, at: date)
        next.sharedURL.operation = token
        next.sharedURL.operationKind = .stage(request, replacing: nil)
        next.sharedURL.failure = nil
        return .handled(
          .init(
            next, reply: .accepted,
            effects: [Effect(token, .stageSharedURL(request, replacing: nil))]))
      } catch let failure as SharedURLInputFailure {
        let effects = clearSharedURL(&next, token: token)
        next.sharedURL.failure = .input(failure)
        return .handled(.init(next, reply: .rejected(.invalidURL), effects: effects))
      } catch { return .reject(state, .invalidURL) }

    case .sharedURLInboxLoaded(let completed, let request, let date, let name, let modified):
      guard envelope.source == .sharedURLInbox, state.sharedURL.operation == completed,
        state.sharedURL.operationKind == .read
      else { return .reject(state, .staleOperation) }
      next.sharedURL.operation = nil
      next.sharedURL.operationKind = nil
      next.sharedURL.localDeviceName = name
      next.sharedURL.localProfileModifiedAt = modified
      guard let request else { return .handled(.init(next)) }
      return receiveSharedURL(next, request: request, date: date, envelope: envelope)

    case .sharedURLInboxStaged(let completed, let result, let date, let metadata):
      guard envelope.source == .sharedURLInbox, state.sharedURL.operation == completed,
        case .stage(let requested, _) = state.sharedURL.operationKind
      else { return .reject(state, .staleOperation) }
      next.sharedURL.operation = nil
      next.sharedURL.operationKind = nil
      if let metadata {
        next.sharedURL.localDeviceName = metadata.name
        next.sharedURL.localProfileModifiedAt = metadata.profileModifiedAt
      }
      switch result {
      case .stored(let request):
        guard request == requested else { return .reject(state, .staleOperation) }
        return receiveSharedURL(next, request: request, date: date, envelope: envelope)
      case .replacementRequired(let existing):
        let cleared = clearSharedURL(&next, token: token, remove: false)
        next.sharedURL.request = requested
        next.sharedURL.replacementID = existing.id
        let deadline = envelope.timestamp + requested.remainingLifetime(at: date)
        next.sharedURL.deadline = deadline
        next.sharedURL.expiryOperation = token
        return .handled(
          .init(
            next,
            effects: cleared + [
              Effect(token, .scheduleSharedURLExpiry(deadline: deadline))
            ]))
      }

    case .sharedURLReplacementConfirmed:
      guard envelope.source == .settings, let request = state.sharedURL.request,
        let existing = state.sharedURL.replacementID, state.sharedURL.operation == nil,
        (state.sharedURL.deadline ?? 0) > envelope.timestamp
      else { return .reject(state, .invalidState) }
      next.sharedURL.operation = token
      next.sharedURL.operationKind = .stage(request, replacing: existing)
      return .handled(
        .init(
          next, reply: .accepted,
          effects: [Effect(token, .stageSharedURL(request, replacing: existing))]))

    case .sharedURLInboxFailed(let completed):
      guard envelope.source == .sharedURLInbox, state.sharedURL.operation == completed else {
        return .reject(state, .staleOperation)
      }
      next.sharedURL.operation = nil
      next.sharedURL.operationKind = nil
      next.sharedURL.failure = .storage
      return .handled(.init(next))

    case .sharedURLRemovalCompleted(let id, let succeeded):
      guard envelope.source == .sharedURLInbox, state.sharedURL.cleanupIDs.contains(id) else {
        return .reject(state, .staleOperation)
      }
      if succeeded {
        next.sharedURL.cleanupIDs.remove(id)
      } else {
        next.sharedURL.failure = .storage
      }
      return .handled(.init(next))

    case .sharedURLCancelled:
      guard envelope.source == .settings else { return .reject(state, .wrongSource) }
      let effects = clearSharedURL(&next, token: token)
      return .handled(.init(next, reply: .accepted, effects: effects))

    case .sharedURLDeadlineReached(let completed):
      guard envelope.source == .idleClock, state.sharedURL.expiryOperation == completed else {
        return .reject(state, .staleOperation)
      }
      if let deadline = state.sharedURL.deadline, envelope.timestamp < deadline {
        return .handled(
          .init(state, effects: [Effect(completed, .scheduleSharedURLExpiry(deadline: deadline))]))
      }
      let effects = clearSharedURL(&next, token: token)
      next.sharedURL.failure = .expired
      return .handled(.init(next, effects: effects))

    case .sharedURLTargetSelected, .sharedURLTargetChangeConfirmed, .sharedURLTargetChangeCancelled,
      .sharedURLRemoteStatusRequested, .sharedURLItemSelected,
      .sharedURLExistingDraftReviewRequested,
      .sharedURLReviewResumed, .sharedURLApplyRequested, .sharedURLDraftApplied:
      return reduceSharedURLSelection(state, envelope, context: context)
    default: return .bubble
    }
  }

  static func receiveSharedURL(
    _ state: RootState, request: SharedURLRequest, date: Date, envelope: EventEnvelope
  ) -> Mediation<RootState> {
    var next = state
    let token = envelope.token(owner: .sharedURLInbox, epoch: state.epoch)
    let remaining = request.remainingLifetime(at: date)
    let cancelled = clearSharedURL(&next, token: token, remove: false)
    guard remaining > 0 else {
      next.sharedURL.failure = .expired
      next.sharedURL.cleanupIDs.insert(request.id)
      return .handled(
        .init(next, effects: cancelled + [Effect(token, .removeSharedURL(request.id))]))
    }
    next.sharedURL.request = request
    let deadline = envelope.timestamp + remaining
    next.sharedURL.deadline = deadline
    next.sharedURL.expiryOperation = token
    return .handled(
      .init(
        next, effects: cancelled + [Effect(token, .scheduleSharedURLExpiry(deadline: deadline))]))
  }

  static func clearSharedURL(
    _ state: inout RootState, token: OperationToken, remove: Bool = true
  ) -> [Effect] {
    let intake = state.sharedURL
    var effects = [intake.operation, intake.expiryOperation].compactMap { operation in
      operation.map { Effect(token, .cancelOperation($0)) }
    }
    var ids = intake.cleanupIDs
    if remove {
      if let id = intake.request?.id { ids.insert(id) }
      if case .stage(let request, _) = intake.operationKind { ids.insert(request.id) }
      effects += ids.map { Effect(token, .removeSharedURL($0)) }
    }
    state.sharedURL = SharedURLIntakeState()
    state.sharedURL.localDeviceName = intake.localDeviceName
    state.sharedURL.localProfileModifiedAt = intake.localProfileModifiedAt
    state.sharedURL.cleanupIDs = ids
    return effects
  }
}
