extension RootMediator {
  static func reduceCloudEventObservation(
    _ state: RootState, _ envelope: EventEnvelope
  ) -> Mediation<RootState> {
    guard envelope.source == .root else { return .reject(state, .wrongSource) }
    guard !state.cloudEventsObserved else { return .handled(.init(state)) }
    var next = state
    next.cloudEventsObserved = true
    return .handled(
      .init(
        next,
        effects: [
          Effect(
            envelope.token(owner: .cloudCatalog, epoch: state.epoch), .observeCatalogCloudEvents),
          Effect(
            envelope.token(owner: .cloudRemote, epoch: state.epoch), .observeRemoteCloudEvents),
        ]))
  }
}
