import KioskCore

extension Presenters {
  static func cameraAndMicrophoneStatus(_ root: RootState, _ draft: ProfileDraft?)
    -> CameraAndMicrophoneStatus?
  {
    guard root.mobileDisplays == nil, draft?.profile.allowsCameraAndMicrophone == true else {
      return nil
    }
    if root.mediaCaptureAccessOperation != nil { return .waiting }
    return root.mediaCaptureAccess.map { $0 == .allowed ? .allowed : .denied }
  }
}
