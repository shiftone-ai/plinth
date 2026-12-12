extension RootMediator {
  static func mediaCaptureAccessResolved(_ state: RootState, _ envelope: EventEnvelope)
    -> Mediation<RootState>
  {
    guard case .mediaCaptureAccessResolved(let completed, let access) = envelope.event else {
      return .bubble
    }
    guard envelope.source == .platform else { return .reject(state, .wrongSource) }
    guard state.mediaCaptureAccessOperation == completed else {
      return .reject(state, .staleOperation)
    }
    var next = state
    next.mediaCaptureAccessOperation = nil
    next.mediaCaptureAccess = access
    return .handled(.init(next))
  }

  static func requestMediaCaptureAccess(
    _ state: inout RootState, for profile: KioskProfile?, token: OperationToken
  ) -> [Effect] {
    guard state.mode == .administration, state.mobileDisplays == nil,
      profile?.allowsCameraAndMicrophone == true, state.mediaCaptureAccessOperation == nil
    else { return [] }
    let request = OperationToken(
      owner: .platform, ownerEpoch: token.ownerEpoch, operationID: token.operationID)
    state.mediaCaptureAccessOperation = request
    return [Effect(request, .requestMediaCaptureAccess)]
  }
}
