extension ExhibitionMediator {
  static func mediaReferenceReply(
    _ state: ExhibitionState, _ address: String, _ operation: OperationToken
  ) -> Reply {
    guard let profile = state.profile, let item = mediaItem(state, loadedBy: operation)
    else { return .navigation(.cancel(.staleOperation)) }
    if let origin = Origin(urlString: address), state.localWebServerOrigins.contains(origin) {
      return .navigation(.cancel(.urlBlocked))
    }
    return .navigation(
      profile.navigation.evaluate(
        address, automaticallyAllowedOrigin: Origin(urlString: item.content)))
  }

  static func beginVideoSequence(_ profile: KioskProfile, _ envelope: EventEnvelope, epoch: UInt64)
    -> [Effect]
  {
    let addresses = profile.items.filter { $0.kind == .video }.map(\.content)
    guard !addresses.isEmpty else { return [] }
    let token = envelope.token(owner: .webSurface, epoch: epoch)
    return [Effect(token, .beginVideoSequence(addresses: addresses))]
  }

  static func preloadNextItem(_ state: inout ExhibitionState, _ envelope: EventEnvelope)
    -> [Effect]
  {
    guard let items = state.profile?.items, items.count > 1 else { return [] }
    let item = items[(state.currentItemIndex + 1) % items.count]
    guard [.image, .video].contains(item.kind), state.preload?.item != item else { return [] }
    let token = envelope.token(owner: .webSurface, epoch: state.epoch)
    state.preload = ItemPreload(operation: token, item: item)
    return [Effect(token, .preloadItem(item))]
  }

  static func cancelPreload(
    _ state: inout ExhibitionState, unlessFor item: ExhibitionItem? = nil, token: OperationToken
  ) -> [Effect] {
    guard let preload = state.preload, preload.item != item else { return [] }
    state.preload = nil
    return [Effect(token, .cancelOperation(preload.operation))]
  }

  private static func mediaItem(_ state: ExhibitionState, loadedBy operation: OperationToken)
    -> ExhibitionItem?
  {
    if let preload = state.preload, preload.operation == operation { return preload.item }
    guard state.operation == operation,
      [.preparing, .loadingHome, .ready].contains(state.phase),
      let item = state.currentItem, [.image, .video, .hls].contains(item.kind)
    else { return nil }
    return item
  }
}
