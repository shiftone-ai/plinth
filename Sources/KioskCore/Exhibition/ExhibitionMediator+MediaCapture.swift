extension ExhibitionMediator {
  static func mediaCaptureReply(_ state: ExhibitionState, _ request: MediaCaptureRequest)
    -> Reply
  {
    guard [.preparing, .loadingHome, .ready].contains(state.phase),
      let profile = state.profile, profile.allowsCameraAndMicrophone,
      let item = state.currentItem, item.kind == .web
    else { return .rejected(.invalidState) }
    guard request.systemAuthorized else { return .rejected(.unauthenticated) }
    let originsAllowed = [request.origin, request.frameOrigin].allSatisfy {
      item.evaluateNavigation($0, policy: profile.navigation) == .allow
    }
    return originsAllowed ? .accepted : .rejected(.urlBlocked)
  }
}
