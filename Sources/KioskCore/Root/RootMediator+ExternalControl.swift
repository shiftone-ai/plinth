extension RootMediator {
  static func reduceExternalControl(
    _ state: RootState, _ envelope: EventEnvelope, context: ReadonlyContext
  ) -> Mediation<RootState>? {
    switch envelope.event {
    case .externalTrackpadInput(let input, let generation):
      return reduceTrackpad(
        state, input: input, generation: generation, envelope: envelope, context: context)
    case .externalWebControlDeliveryFailed(let operation):
      guard envelope.source == .webSurface else { return .reject(state, .wrongSource) }
      guard operation.owner == .root, operation.ownerEpoch == state.epoch,
        operation.webGeneration == context.webGeneration,
        state.mode == .exhibiting, context.webAvailable
      else { return .reject(state, .staleOperation) }
      var next = state
      if state.activeProfile?.externalInputMode == .deviceTrackpad {
        next.externalControlStopReason = .inputDeliveryFailed
      }
      return hold(next, token: envelope.token(owner: .root, epoch: state.epoch))

    case .externalWebControlExecutionRequested(let operation):
      guard envelope.source == .webSurface else { return .reject(state, .wrongSource) }
      guard operation.owner == .root, operation.ownerEpoch == state.epoch,
        operation.webGeneration == context.webGeneration
      else { return .reject(state, .staleOperation) }
      guard state.mode == .exhibiting, context.webAvailable,
        state.activeProfile?.exhibitionDestination == .externalDisplay,
        state.activeProfile.map(state.canRun) == true,
        state.mobileDisplays?.externalDisplayOnly == true,
        state.mobileDisplays?.externalAvailable == true
      else { return .reject(state, .invalidState) }
      return .handled(.init(state, reply: .accepted))

    case .externalWebControlRequested(let control, let generation):
      guard envelope.source == .platform else { return .reject(state, .wrongSource) }
      guard generation == context.webGeneration else { return .reject(state, .staleOperation) }
      guard state.activeProfile?.externalInputMode != .deviceTrackpad else {
        return .reject(state, .invalidState)
      }
      return deliverExternalControl(
        state, control, generation: generation, envelope: envelope, context: context)

    default: return nil
    }
  }

  private static func reduceTrackpad(
    _ state: RootState, input: ExternalTrackpadInput, generation: UInt64,
    envelope: EventEnvelope, context: ReadonlyContext
  ) -> Mediation<RootState> {
    guard envelope.source == .platform else { return .reject(state, .wrongSource) }
    guard generation == context.webGeneration else { return .reject(state, .staleOperation) }
    guard let profile = state.activeProfile,
      profile.externalInputMode == .deviceTrackpad,
      state.canRun(profile), state.mode == .exhibiting,
      context.webAvailable
    else { return .reject(state, .invalidState) }
    let point = state.externalPointer ?? .init(x: 0.5, y: 0.5)
    let control: ExternalWebControl
    switch input {
    case .move(let dx, let dy):
      guard dx.isFinite, dy.isFinite else { return .reject(state, .invalidState) }
      control = .move(
        .init(
          x: min(1, max(0, point.x + dx)), y: min(1, max(0, point.y + dy))))
    case .tap:
      guard !state.externalButtonDown else { return .reject(state, .invalidState) }
      control = .activate(point)
    case .press: control = .press(point)
    case .release: control = .release(point)
    case .cancelPress: control = .cancelPress
    case .scroll(let dx, let dy):
      if state.externalButtonDown {
        return deliverExternalControl(
          state, .cancelPress, generation: generation, envelope: envelope, context: context)
      }
      control = .scroll(dx: dx, dy: dy)
    }
    return deliverExternalControl(
      state, control, generation: generation, envelope: envelope, context: context)
  }

  private static func deliverExternalControl(
    _ state: RootState, _ control: ExternalWebControl, generation: UInt64,
    envelope: EventEnvelope, context: ReadonlyContext
  ) -> Mediation<RootState> {
    var next = state
    guard state.mode == .exhibiting, context.webAvailable,
      state.activeProfile?.exhibitionDestination == .externalDisplay,
      state.mobileDisplays?.externalDisplayOnly == true,
      state.mobileDisplays?.externalAvailable == true, control.isValid
    else { return .reject(state, .invalidState) }
    if case .scroll = control, state.activeProfile?.interaction.allowsScroll != true {
      return .reject(state, .invalidState)
    }
    switch control {
    case .move(let point):
      if state.externalButtonDown, state.externalPressGeneration != generation {
        return .reject(state, .staleOperation)
      }
      if state.externalButtonDown, state.activeProfile?.interaction.allowsDrag != true {
        return .reject(state, .invalidState)
      }
      next.externalPointer = point
    case .press(let point):
      guard !state.externalButtonDown else { return .reject(state, .invalidState) }
      next.externalButtonDown = true
      next.externalPressGeneration = generation
      next.externalPointer = point
    case .release(let point):
      guard state.externalButtonDown, state.externalPressGeneration == generation else {
        return .reject(state, .invalidState)
      }
      next.externalButtonDown = false
      next.externalPressGeneration = nil
      next.externalPointer = point
    case .cancelPress:
      guard state.externalButtonDown else { return .handled(.init(state, reply: .accepted)) }
      next.externalButtonDown = false
      next.externalPressGeneration = nil
    case .activate(let point): next.externalPointer = point
    case .scroll: break
    }
    let operation = envelope.token(owner: .root, epoch: state.epoch, generation: generation)
    return .handled(
      .init(
        next, reply: .accepted,
        effects: [Effect(operation, .controlExternalWeb(control))],
        childControls: [.init(.exhibition, .visitorActivity)]))
  }
}
