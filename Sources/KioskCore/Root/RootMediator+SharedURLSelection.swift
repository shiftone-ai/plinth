import Foundation

extension RootMediator {
  static func reduceSharedURLSelection(
    _ state: RootState, _ envelope: EventEnvelope, context: ReadonlyContext
  ) -> Mediation<RootState> {
    var next = state
    let token = envelope.token(owner: .sharedURLInbox, epoch: state.epoch)
    if case .sharedURLDraftApplied(let id) = envelope.event {
      guard envelope.source == .administration, state.sharedURL.request?.id == id,
        state.sharedURL.target == .thisDevice
      else { return .reject(state, .staleOperation) }
      let effects = clearSharedURL(&next, token: token)
      return .handled(.init(next, effects: effects))
    }
    guard envelope.source == .settings, state.sharedURL.isCurrent(at: envelope.timestamp) else {
      return .reject(state, .invalidState)
    }
    switch envelope.event {
    case .sharedURLTargetSelected(let target):
      if case .otherDevice(let id) = target {
        guard state.mode == .administration,
          sharedURLRemoteAuthorized(state, id: id)
        else { return .reject(state, .unauthenticated) }
      }
      if let previous = state.sharedURL.target, previous != target {
        next.sharedURL.targetChangePending = true
        return .handled(.init(next, reply: .accepted))
      }
      next.sharedURL.target = target
      next.sharedURL.itemID = nil
      return .handled(.init(next, reply: .accepted))

    case .sharedURLTargetChangeConfirmed:
      guard state.sharedURL.targetChangePending else { return .reject(state, .invalidState) }
      let effects = clearSharedURL(&next, token: token)
      return .handled(.init(next, reply: .accepted, effects: effects))

    case .sharedURLTargetChangeCancelled:
      next.sharedURL.targetChangePending = false
      return .handled(.init(next, reply: .accepted))

    case .sharedURLRemoteStatusRequested(let requestID):
      guard state.mode == .administration, case .otherDevice(let id) = state.sharedURL.target,
        state.remote.editing?.hasChanges != true,
        ![.sending, .waiting, .accepted, .applying].contains(
          state.remote.outgoingCommand?.phase ?? .idle)
      else { return .reject(state, .invalidState) }
      next.remote.selectedTab = .otherDevices
      let selection = EventEnvelope(
        eventID: envelope.eventID, source: envelope.source,
        timestamp: envelope.timestamp, event: .remoteDeviceSelected(id))
      guard case .handled(let selected) = reduceRemoteManagement(next, selection),
        selected.reply == .accepted
      else { return .reject(state, .invalidState) }
      let read = EventEnvelope(
        eventID: envelope.eventID, source: envelope.source,
        timestamp: envelope.timestamp, event: .remoteStatusRequested(requestID))
      return reduceRemoteCommands(selected.state, read, context: context)

    case .sharedURLItemSelected(let id):
      guard state.mode == .administration, let profile = sharedURLTargetProfile(state),
        profile.items.contains(where: { $0.id == id && $0.kind == .web })
      else { return .reject(state, .invalidProfile) }
      next.sharedURL.itemID = id
      return .handled(.init(next, reply: .accepted))

    case .sharedURLExistingDraftReviewRequested:
      next.sharedURL.reviewingExistingDraft = true
      return .handled(.init(next, reply: .accepted))
    case .sharedURLReviewResumed:
      next.sharedURL.reviewingExistingDraft = false
      return .handled(.init(next, reply: .accepted))

    case .sharedURLApplyRequested:
      guard state.mode == .administration, state.saveOperation == nil,
        !state.sharedURL.targetChangePending,
        state.credentialOperation == nil, state.biometricOperation == nil,
        let request = state.sharedURL.request, let id = state.sharedURL.itemID,
        let profile = sharedURLTargetProfile(state),
        profile.items.contains(where: { $0.id == id && $0.kind == .web })
      else { return .reject(state, .invalidState) }
      switch state.sharedURL.target {
      case .thisDevice:
        guard !context.hasUnsavedDraft else { return .reject(state, .unsavedDraft) }
        next.remote.selectedTab = .thisDevice
        return .handled(
          .init(
            next, reply: .accepted,
            childControls: [.init(.administration, .applySharedURLToDraft(request, itemID: id))]))
      case .otherDevice(let targetID):
        guard state.remote.selectedDeviceID == targetID,
          let target = state.remote.devices.first(where: { $0.id == targetID }),
          let grant = state.remote.installation?.approvedTargets[targetID],
          grant.accountIdentifier == state.remote.accountIdentifier,
          grant.signingPublicKey == target.signingPublicKey,
          grant.agreementPublicKey == target.agreementPublicKey,
          state.remote.sessionOperation != nil,
          state.remote.outgoingCommand?.phase == .processed,
          state.remote.editing?.hasChanges != true
        else { return .reject(state, .invalidState) }
        var editing = RemoteEditingState(targetID: targetID, baseProfile: profile)
        guard editing.draft.profile.replaceWebURL(request.url, itemID: id) else {
          return .reject(state, .invalidProfile)
        }
        next.remote.editing = editing
        next.remote.selectedTab = .otherDevices
        let effects = clearSharedURL(&next, token: token)
        return .handled(.init(next, reply: .accepted, effects: effects))
      case nil: return .reject(state, .invalidState)
      }
    default: return .bubble
    }
  }

  public static func sharedURLTargetProfile(_ state: RootState) -> KioskProfile? {
    switch state.sharedURL.target {
    case .thisDevice:
      return state.savedProfile ?? KioskProfile(startURL: "", navigation: .init(rules: []))
    case .otherDevice(let id):
      guard state.remote.selectedDeviceID == id else { return nil }
      return state.remote.selectedSnapshot?.savedProfile
    case nil: return nil
    }
  }
}
