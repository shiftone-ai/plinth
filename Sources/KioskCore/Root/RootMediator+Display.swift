extension RootMediator {
  static func reduceDisplay(
    _ state: RootState, _ envelope: EventEnvelope, context: ReadonlyContext
  ) -> Mediation<RootState> {
    switch envelope.event {
    case .prepareExternalSceneRequested, .externalScenePrepared, .externalScenePreparationFailed:
      return reduceExternalScene(state, envelope)
    case .mobileDisplaysChanged:
      return reduceMobileDisplay(state, envelope)
    case .displayRecoveryDeadlineReached(let completed):
      return displayRecoveryDeadline(state, envelope, completed: completed)
    case .macDisplaysChanged(let displays):
      return reduceMacDisplays(state, envelope, displays: displays)
    case .displayCountChanged(let count):
      guard envelope.source == .platform else { return .reject(state, .wrongSource) }
      var next = state
      next.displayCount = count
      next.foregroundResume = .none
      if requiresStableDisplay(state) {
        return hold(next, token: envelope.token(owner: .root, epoch: state.epoch))
      }
      return .handled(.init(next))
    default: return .bubble
    }
  }

  private static func reduceExternalScene(
    _ state: RootState, _ envelope: EventEnvelope
  ) -> Mediation<RootState> {
    var next = state
    let token = envelope.token(owner: .root, epoch: state.epoch)
    switch envelope.event {
    case .prepareExternalSceneRequested:
      guard envelope.source == .settings, state.mode == .administration,
        state.mobileDisplays?.canPrepareExhibitionWindow == true,
        state.externalSceneOperation == nil
      else { return .reject(state, .invalidState) }
      next.externalSceneOperation = token
      next.externalScenePreparationFailed = false
      return .handled(
        .init(next, reply: .accepted, effects: [Effect(token, .prepareExternalScene)]))

    case .externalScenePrepared(let completed), .externalScenePreparationFailed(let completed):
      guard envelope.source == .platform, state.externalSceneOperation == completed else {
        return .reject(state, .staleOperation)
      }
      next.externalSceneOperation = nil
      if case .externalScenePreparationFailed = envelope.event {
        next.externalScenePreparationFailed = true
      }
      return .handled(.init(next))

    default: return .bubble
    }
  }

  private static func reduceMobileDisplay(
    _ state: RootState, _ envelope: EventEnvelope
  ) -> Mediation<RootState> {
    var next = state
    let token = envelope.token(owner: .root, epoch: state.epoch)
    switch envelope.event {
    case .mobileDisplaysChanged(let availability):
      guard envelope.source == .platform else { return .reject(state, .wrongSource) }
      next.mobileDisplays = availability
      if state.activeProfile?.exhibitionDestination == .externalDisplay,
        !availability.externalConnected
      {
        next.foregroundResume = .none
      }
      if state.mode == .safeHold, next.foregroundResume == .awaitingDisplay,
        !state.administratorSession, let profile = state.activeProfile, next.canRun(profile)
      {
        next.foregroundResume = .awaitingStop
        return .handled(.init(next, childControls: [.init(.exhibition, .stopExhibition)]))
      }
      guard requiresStableDisplay(state) else { return .handled(.init(next)) }
      if state.mode == .enteringKiosk, state.presentationOperation != nil,
        state.activeProfile?.exhibitionDestination == .externalDisplay,
        availability.deviceAvailable, availability.supportsExternalDisplay
      {
        // Preparing the display can replace its Scene. The owned native operation is bounded;
        // it reports failure if no usable Scene arrives. Once acquired, disconnects stop at once.
        return .handled(.init(next))
      }
      if state.activeProfile?.exhibitionDestination == .externalDisplay,
        state.mobileDisplays?.externalDisplayOnly != availability.externalDisplayOnly
      {
        return hold(next, token: token)
      }
      if let profile = state.activeProfile, !next.canRun(profile) {
        return hold(next, token: token)
      }
      return .handled(.init(next))

    default: return .bubble
    }
  }

  private static func settleDisplay(
    _ state: RootState, _ envelope: EventEnvelope, deadline: Double
  ) -> Mediation<RootState> {
    var next = state
    let token = envelope.token(owner: .root, epoch: state.epoch)
    next.macDisplayRecovery = .settling(token, deadline: deadline)
    return .handled(
      .init(
        next,
        effects: [
          Effect(token, .refreshMacPresentation),
          Effect(token, .scheduleDisplayRecovery(deadline: deadline)),
        ]))
  }

  private static func displayRecoveryDeadline(
    _ state: RootState, _ envelope: EventEnvelope, completed: OperationToken
  ) -> Mediation<RootState> {
    guard envelope.source == .idleClock,
      case .settling(completed, let deadline) = state.macDisplayRecovery
    else { return .reject(state, .staleOperation) }
    guard envelope.timestamp >= deadline else {
      return settleDisplay(state, envelope, deadline: deadline)
    }
    var next = state
    next.macDisplayRecovery = .awaitingStop
    return .handled(.init(next, childControls: [.init(.exhibition, .stopExhibition)]))
  }

  private static func reduceMacDisplays(
    _ state: RootState, _ envelope: EventEnvelope, displays: [DisplayDescriptor]
  ) -> Mediation<RootState> {
    guard envelope.source == .platform else { return .reject(state, .wrongSource) }
    // Presentation options also post this notification without changing the output geometry.
    guard state.macDisplays != displays else { return .handled(.init(state)) }
    var next = state
    let token = envelope.token(owner: .root, epoch: state.epoch)
    next.macDisplays = displays
    next.foregroundResume = .none
    next.displayCount = displays.count
    guard let target = state.activeMacDisplayID else {
      return requiresStableDisplay(state) ? hold(next, token: token) : .handled(.init(next))
    }
    let targetConnected = displays.contains { $0.id == target }
    let canRecover =
      state.macDisplayRecovery != nil || state.mode == .exhibiting || state.mode == .enteringKiosk
    if !canRecover {
      let transition =
        requiresStableDisplay(state) ? hold(next, token: token) : .handled(.init(next))
      guard !targetConnected, state.presentationAcquired,
        [.safeHold, .paused, .unlocking].contains(state.mode),
        case .handled(var updated) = transition
      else { return transition }
      updated.effects.append(Effect(token, .refreshMacPresentation))
      return .handled(updated)
    }
    if !targetConnected {
      next.macDisplayRecovery = .waitingForDisplay
      guard case .handled(var stopped) = hold(next, token: token) else { return .bubble }
      stopped.effects.append(Effect(token, .refreshMacPresentation))
      return .handled(stopped)
    }
    if state.macDisplayRecovery != nil {
      return settleDisplay(next, envelope, deadline: envelope.timestamp + 2)
    }
    if state.macDisplays?.map(\.id) == displays.map(\.id),
      state.macDisplays?.first(where: { $0.id == target })?.frame
        != displays.first(where: { $0.id == target })?.frame
    {
      return hold(next, token: token)
    }
    return .handled(.init(next, effects: [Effect(token, .refreshMacPresentation)]))
  }

}
