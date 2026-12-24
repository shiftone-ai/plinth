public enum ExhibitionMediator {
  public static func reduce(_ state: ExhibitionState, _ envelope: EventEnvelope) -> Mediation<
    ExhibitionState
  > {
    var next = state
    switch envelope.event {
    case .localWebServerOriginsChanged(let origins):
      guard envelope.source == .root else { return .reject(state, .wrongSource) }
      next.localWebServerOrigins = origins
      return .handled(.init(next))
    case .mediaReferenceRequested(let address, let generation):
      guard envelope.source == .webSurface else { return .reject(state, .wrongSource) }
      guard generation == state.generation,
        [.preparing, .loadingHome, .ready].contains(state.phase),
        let profile = state.profile, let item = state.currentItem,
        [.image, .video, .hls].contains(item.kind)
      else { return .handled(.init(state, reply: .navigation(.cancel(.staleOperation)))) }
      if let origin = Origin(urlString: address), state.localWebServerOrigins.contains(origin) {
        return .handled(.init(state, reply: .navigation(.cancel(.urlBlocked))))
      }
      return .handled(
        .init(
          state,
          reply: .navigation(
            profile.navigation.evaluate(
              address, automaticallyAllowedOrigin: Origin(urlString: item.content)))))
    case .webCapabilityRequested(_, let generation):
      guard envelope.source == .webSurface else { return .reject(state, .wrongSource) }
      guard generation == state.generation else { return .reject(state, .staleOperation) }
      return .reject(state, .unsupportedWindow)
    case .mediaCaptureRequested(let request, let generation):
      guard envelope.source == .webSurface else { return .reject(state, .wrongSource) }
      guard generation == state.generation else { return .reject(state, .staleOperation) }
      return .handled(.init(state, reply: mediaCaptureReply(state, request)))
    case .activateExhibition(let profile):
      guard envelope.source == .root else { return .reject(state, .wrongSource) }
      guard state.phase == .inactive else { return .reject(state, .invalidState) }
      guard profile.validationIssues.isEmpty else { return .reject(state, .invalidProfile) }
      next.profile = profile
      next.currentItemIndex = 0
      next.lap = 0
      next.failedItems = []
      next.idleOperation = nil
      next.idleDeadline = nil
      next.generation += 1
      next.phase = .preparing
      next.resetMode = profile.resetMode
      let token = envelope.token(
        owner: .exhibition, epoch: state.epoch, generation: next.generation)
      next.operation = token
      let mode: SurfaceDataMode =
        profile.resetMode == .retainWebsiteData ? .openPersistentStore : .newVisitorSession
      return .handled(
        .init(
          next,
          effects: [Effect(token, .createSurface(mode, interaction: profile.interaction))]))

    case .surfaceCreated(let completed):
      guard envelope.source == .webSurface else { return .reject(state, .wrongSource) }
      guard state.operation == completed, [.preparing, .recreatingSurface].contains(state.phase),
        let profile = state.profile, let item = state.currentItem
      else { return .reject(state, .staleOperation) }
      next.surfaceExists = true
      if state.phase == .recreatingSurface { next.phase = .loadingHome }
      let token = envelope.token(
        owner: .exhibition, epoch: state.epoch, generation: state.generation)
      next.operation = token
      next.pageLoad = .loading
      let load: Effect.Kind =
        item.kind == .web ? .load(item.content) : .loadItem(item, navigation: profile.navigation)
      var effects: [Effect] = []
      if [.image, .video, .hls].contains(item.kind) {
        let timer = envelope.token(owner: .idleClock, epoch: state.epoch)
        let deadline = envelope.timestamp + ExhibitionItem.mediaLoadTimeout
        next.itemLoadOperation = timer
        next.itemLoadDeadline = deadline
        effects.append(Effect(timer, .scheduleItemLoad(deadline: deadline)))
      }
      effects.append(Effect(token, load))
      return .handled(.init(next, effects: effects))

    case .webNavigationBegan(let started):
      guard envelope.source == .webSurface else { return .reject(state, .wrongSource) }
      guard state.operation == started, [.preparing, .loadingHome, .ready].contains(state.phase)
      else {
        return .reject(state, .staleOperation)
      }
      next.pageLoad = .loading
      return .handled(.init(next))

    case .webFinished(let completed), .itemReady(let completed):
      guard envelope.source == .webSurface else { return .reject(state, .wrongSource) }
      guard state.operation == completed, [.preparing, .loadingHome, .ready].contains(state.phase)
      else {
        return .reject(state, .staleOperation)
      }
      next.phase = .ready
      next.pageLoad = .settled
      next.retryAttempt = 0
      next.failedItems = []
      var effects: [Effect] = []
      if let timer = state.itemLoadOperation {
        next.itemLoadOperation = nil
        next.itemLoadDeadline = nil
        effects.append(Effect(completed, .cancelOperation(timer)))
      }
      if state.itemDeadline == nil, let duration = state.currentItem?.advance.duration {
        let token = envelope.token(
          owner: .exhibition, epoch: state.epoch, generation: state.generation)
        let deadline = envelope.timestamp + duration
        next.itemOperation = token
        next.itemDeadline = deadline
        effects.append(Effect(token, .scheduleItem(deadline: deadline)))
      }
      return .handled(
        .init(
          next,
          effects: effects,
          parentEvents: [.preparing, .loadingHome].contains(state.phase) ? [.exhibitionReady] : []))

    case .itemEnded(let completed):
      guard envelope.source == .webSurface else { return .reject(state, .wrongSource) }
      guard state.operation == completed, state.phase == .ready, state.currentItem?.kind == .video
      else { return .reject(state, .staleOperation) }
      return advance(state, envelope)

    case .itemDeadlineReached(let completed):
      guard envelope.source == .idleClock else { return .reject(state, .wrongSource) }
      guard state.itemOperation == completed, state.phase == .ready,
        let deadline = state.itemDeadline
      else { return .reject(state, .staleOperation) }
      if envelope.timestamp < deadline {
        let token = envelope.token(
          owner: .exhibition, epoch: state.epoch, generation: state.generation)
        next.itemOperation = token
        return .handled(.init(next, effects: [Effect(token, .scheduleItem(deadline: deadline))]))
      }
      return advance(state, envelope)

    case .itemLoadDeadlineReached(let completed):
      guard envelope.source == .idleClock else { return .reject(state, .wrongSource) }
      guard state.itemLoadOperation == completed, let deadline = state.itemLoadDeadline
      else { return .reject(state, .staleOperation) }
      if envelope.timestamp < deadline {
        let token = envelope.token(owner: .idleClock, epoch: state.epoch)
        next.itemLoadOperation = token
        return .handled(
          .init(next, effects: [Effect(token, .scheduleItemLoad(deadline: deadline))]))
      }
      return recover(state, envelope, failure: .timeout)

    case .webCommitted(let completed, let url):
      guard envelope.source == .webSurface else { return .reject(state, .wrongSource) }
      guard state.operation == completed, [.preparing, .loadingHome, .ready].contains(state.phase),
        let profile = state.profile, let item = state.currentItem, item.kind == .web
      else { return .reject(state, .staleOperation) }
      guard item.evaluateNavigation(url, policy: profile.navigation) == .allow else {
        return .reject(state, .urlBlocked)
      }
      next.currentURL = url
      if state.phase == .ready && state.idleDeadline == nil && url != item.content {
        return engage(next, envelope)
      }
      return .handled(.init(next))

    case .navigationRequested(
      let url, let generation, let mainFrame, let newWindow, let isGET, let supported):
      guard envelope.source == .webSurface else { return .reject(state, .wrongSource) }
      guard generation == state.generation,
        [.preparing, .loadingHome, .ready].contains(state.phase),
        let profile = state.profile, let item = state.currentItem
      else {
        return .handled(.init(state, reply: .navigation(.cancel(.staleOperation))))
      }
      guard !newWindow || isGET else {
        return .handled(.init(state, reply: .navigation(.cancel(.unsupportedWindow))))
      }
      if let origin = Origin(urlString: url), state.localWebServerOrigins.contains(origin) {
        return .handled(.init(state, reply: .navigation(.cancel(.urlBlocked))))
      }
      let decision: NavigationDecision =
        item.kind == .html
        ? (supported && !newWindow && url == "about:blank" ? .allow : .cancel(.urlBlocked))
        : supported
          ? item.evaluateNavigation(
            url, policy: profile.navigation, enforceOriginRules: mainFrame || newWindow)
          : .cancel(.unsupportedWindow)
      if mainFrame && decision != .allow {
        if state.phase == .preparing || state.phase == .loadingHome {
          if case .handled(var failed) = recover(state, envelope, failure: .policyDenied) {
            failed.reply = .navigation(decision)
            return .handled(failed)
          }
        }
        next.pageLoad = .settled
        return .handled(.init(next, reply: .navigation(decision)))
      }
      if newWindow && decision == .allow {
        let token = envelope.token(
          owner: .exhibition, epoch: state.epoch, generation: state.generation)
        next.operation = token
        return .handled(
          .init(
            next, reply: .navigation(.cancel(.unsupportedWindow)),
            effects: [Effect(token, .load(url))]))
      }
      return .handled(.init(state, reply: .navigation(decision)))

    case .visitorActivity:
      guard envelope.source == .root else { return .reject(state, .wrongSource) }
      guard state.inputAvailable else { return .reject(state, .invalidState) }
      return engage(state, envelope)

    case .idleDeadlineReached(let completed):
      guard envelope.source == .idleClock else { return .reject(state, .wrongSource) }
      guard state.phase != .inactive, state.phase != .unavailable, state.idleOperation == completed,
        let deadline = state.idleDeadline
      else {
        return .reject(state, .staleOperation)
      }
      if envelope.timestamp < deadline {
        let token = envelope.token(
          owner: .exhibition, epoch: state.epoch, generation: state.generation)
        next.idleOperation = token
        return .handled(.init(next, effects: [Effect(token, .scheduleIdle(deadline: deadline))]))
      }
      if state.phase == .quiescing {
        next.currentItemIndex = 0
        next.lap = 0
        next.failedItems = []
        next.idleOperation = nil
        next.idleDeadline = nil
        next.resetMode = state.profile?.resetMode ?? .newVisitorSession
        return .handled(.init(next))
      }
      return quiesce(
        state, envelope, stopping: false, mode: state.profile?.resetMode ?? .newVisitorSession)

    case .resetExhibition(let mode):
      guard envelope.source == .root else { return .reject(state, .wrongSource) }
      guard [.preparing, .loadingHome, .ready, .recovering, .unavailable].contains(state.phase)
      else {
        return .reject(state, .invalidState)
      }
      return quiesce(state, envelope, stopping: false, mode: mode)

    case .stopExhibition:
      guard envelope.source == .root else { return .reject(state, .wrongSource) }
      if state.phase == .inactive {
        return .handled(.init(state, parentEvents: [.exhibitionStopped]))
      }
      if state.phase == .quiescing {
        next.stopping = true
        return .handled(.init(next))
      }
      return quiesce(state, envelope, stopping: true, mode: state.resetMode)

    case .surfaceReleased(let completed):
      guard envelope.source == .webSurface else { return .reject(state, .wrongSource) }
      guard state.releaseOperation == completed else { return .reject(state, .staleOperation) }
      next.releaseOperation = nil
      next.surfaceExists = false
      if state.phase == .recovering {
        return next.retryDue ? prepareRetry(next, envelope) : .handled(.init(next))
      }
      guard state.phase == .quiescing else { return .reject(state, .invalidState) }
      if state.stopping {
        next.phase = .inactive
        next.profile = nil
        next.operation = nil
        return .handled(
          .init(
            next, effects: [Effect(completed, .removeDownloadedVideos)],
            parentEvents: [.exhibitionStopped]))
      }
      let token = envelope.token(
        owner: .exhibition, epoch: state.epoch, generation: state.generation)
      next.phase = .recreatingSurface
      next.operation = token
      return .handled(
        .init(
          next,
          effects: [
            recreateSurface(state, token: token, mode: state.resetMode)
          ]))

    case .webFailed(let completed, let failure):
      guard envelope.source == .webSurface else { return .reject(state, .wrongSource) }
      guard state.operation == completed, [.preparing, .loadingHome, .ready].contains(state.phase)
      else {
        return .reject(state, .staleOperation)
      }
      return recover(state, envelope, failure: failure)

    case .webProcessTerminated(let generation):
      guard envelope.source == .webSurface else { return .reject(state, .wrongSource) }
      guard generation == state.generation,
        [.preparing, .loadingHome, .ready].contains(state.phase)
      else {
        return .reject(state, .staleOperation)
      }
      return recover(state, envelope, failure: .processTerminated)

    case .retryDeadlineReached(let completed):
      guard envelope.source == .idleClock else { return .reject(state, .wrongSource) }
      guard state.phase == .recovering, state.retryOperation == completed,
        let deadline = state.retryDeadline
      else { return .reject(state, .staleOperation) }
      if envelope.timestamp < deadline {
        let token = envelope.token(
          owner: .exhibition, epoch: state.epoch, generation: state.generation)
        next.retryOperation = token
        return .handled(.init(next, effects: [Effect(token, .scheduleRetry(deadline: deadline))]))
      }
      next.retryOperation = nil
      next.retryDue = true
      return next.releaseOperation == nil ? prepareRetry(next, envelope) : .handled(.init(next))
    default: return .bubble
    }
  }

  private static func engage(_ state: ExhibitionState, _ envelope: EventEnvelope) -> Mediation<
    ExhibitionState
  > {
    guard let profile = state.profile else { return .reject(state, .invalidState) }
    var next = state
    let deadline = envelope.timestamp + profile.idleTimeout
    next.idleDeadline = deadline
    if state.idleOperation != nil { return .handled(.init(next)) }
    let token = envelope.token(owner: .exhibition, epoch: state.epoch, generation: state.generation)
    next.idleOperation = token
    return .handled(.init(next, effects: [Effect(token, .scheduleIdle(deadline: deadline))]))
  }

  private static func cancellations(_ state: ExhibitionState, token: OperationToken) -> [Effect] {
    [
      state.operation, state.idleOperation, state.retryOperation, state.itemOperation,
      state.itemLoadOperation,
    ].compactMap { $0 }.map { Effect(token, .cancelOperation($0)) }
  }

  private static func quiesce(
    _ state: ExhibitionState, _ envelope: EventEnvelope,
    stopping: Bool, mode: ResetMode, advancingTo: Int? = nil
  ) -> Mediation<ExhibitionState> {
    var next = state
    next.generation += 1
    next.phase = .quiescing
    next.pageLoad = .settled
    next.stopping = stopping
    next.resetMode = mode
    next.operation = nil
    next.idleOperation = nil
    next.idleDeadline = nil
    next.retryOperation = nil
    next.retryDeadline = nil
    next.currentURL = nil
    next.itemOperation = nil
    next.itemDeadline = nil
    next.itemLoadOperation = nil
    next.itemLoadDeadline = nil
    next.currentItemIndex = advancingTo ?? 0
    if advancingTo == nil {
      next.lap = 0
      next.failedItems = []
    }
    let token = envelope.token(owner: .exhibition, epoch: state.epoch, generation: state.generation)
    var effects = cancellations(state, token: token)
    if advancingTo != nil, let deadline = state.idleDeadline {
      next.idleDeadline = deadline
      next.idleOperation = token
      effects.append(Effect(token, .scheduleIdle(deadline: deadline)))
    }
    if let pendingRelease = state.releaseOperation {
      next.releaseOperation = pendingRelease
    } else if state.surfaceExists
      || (state.operation != nil && [.preparing, .recreatingSurface].contains(state.phase))
    {
      let release = envelope.token(
        owner: .exhibition, epoch: state.epoch, generation: state.generation)
      next.releaseOperation = release
      effects.append(Effect(release, .releaseSurface(generation: state.generation)))
    } else if stopping {
      next.phase = .inactive
      next.profile = nil
      effects.append(Effect(token, .removeDownloadedVideos))
      return .handled(.init(next, effects: effects, parentEvents: [.exhibitionStopped]))
    } else {
      next.phase = .recreatingSurface
      next.operation = token
      effects.append(recreateSurface(state, token: token, mode: mode))
    }
    return .handled(.init(next, effects: effects))
  }

  private static func recover(
    _ state: ExhibitionState, _ envelope: EventEnvelope,
    failure: WebFailure
  ) -> Mediation<ExhibitionState> {
    guard let profile = state.profile else { return .reject(state, .invalidState) }
    var next = state
    next.generation += 1
    next.operation = nil
    next.pageLoad = .settled
    next.idleOperation = nil
    next.idleDeadline = nil
    next.itemOperation = nil
    next.itemDeadline = nil
    next.itemLoadOperation = nil
    next.itemLoadDeadline = nil
    let token = envelope.token(owner: .exhibition, epoch: state.epoch, generation: next.generation)
    var effects = cancellations(state, token: token)
    if !failure.canRetry || state.retryAttempt >= profile.recovery.maximumAttempts {
      if let item = state.currentItem { next.failedItems.insert(item.id) }
      if next.failedItems.count < profile.items.count {
        var failed = state
        failed.failedItems = next.failedItems
        return advance(failed, envelope)
      }
      next.phase = .unavailable
      return .handled(.init(next, effects: effects, parentEvents: [.exhibitionUnavailable]))
    }
    next.phase = .recovering
    if let deadline = state.idleDeadline {
      next.idleOperation = token
      next.idleDeadline = deadline
      effects.append(Effect(token, .scheduleIdle(deadline: deadline)))
    }
    next.retryAttempt += 1
    next.retryDue = false
    let deadline = envelope.timestamp + profile.recovery.delay
    next.retryDeadline = deadline
    next.retryOperation = token
    if state.surfaceExists {
      let release = envelope.token(
        owner: .exhibition, epoch: state.epoch, generation: state.generation)
      next.releaseOperation = release
      effects.append(Effect(release, .releaseSurface(generation: state.generation)))
    }
    effects.append(Effect(token, .scheduleRetry(deadline: deadline)))
    return .handled(.init(next, effects: effects))
  }

  private static func advance(_ state: ExhibitionState, _ envelope: EventEnvelope)
    -> Mediation<ExhibitionState>
  {
    guard let profile = state.profile, !profile.items.isEmpty else {
      return .reject(state, .invalidState)
    }
    let index = (state.currentItemIndex + 1) % profile.items.count
    var next = state
    if index == 0 { next.lap &+= 1 }
    next.retryAttempt = 0
    return quiesce(next, envelope, stopping: false, mode: .retainWebsiteData, advancingTo: index)
  }

  private static func prepareRetry(_ state: ExhibitionState, _ envelope: EventEnvelope)
    -> Mediation<ExhibitionState>
  {
    var next = state
    let token = envelope.token(owner: .exhibition, epoch: state.epoch, generation: state.generation)
    next.phase = .preparing
    next.operation = token
    next.retryOperation = nil
    next.retryDeadline = nil
    next.retryDue = false
    return .handled(
      .init(
        next,
        effects: [
          recreateSurface(state, token: token, mode: state.resetMode)
        ]))
  }

  private static func recreateSurface(
    _ state: ExhibitionState, token: OperationToken, mode: ResetMode
  ) -> Effect {
    let dataMode: SurfaceDataMode
    switch (mode, state.profile?.resetMode) {
    case (.retainWebsiteData, _): dataMode = .retainWebsiteData
    case (.newVisitorSession, .retainWebsiteData): dataMode = .resetPersistentStore
    case (.newVisitorSession, _): dataMode = .newVisitorSession
    }
    return Effect(
      token, .createSurface(dataMode, interaction: state.profile?.interaction ?? .init()))
  }
}
