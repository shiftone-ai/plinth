import AVFoundation
import KioskCore
import KioskRuntime

@MainActor
public final class MediaCaptureAccessAdapter: MediaCaptureAccessPort {
  public init() {}

  public func requestAccess() async -> MediaCaptureAccess {
    let camera = await AVCaptureDevice.requestAccess(for: .video)
    let microphone = await AVCaptureDevice.requestAccess(for: .audio)
    return camera && microphone ? .allowed : .denied
  }

  public func allows(camera: Bool, microphone: Bool) -> Bool {
    (!camera || AVCaptureDevice.authorizationStatus(for: .video) == .authorized)
      && (!microphone || AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
  }
}
