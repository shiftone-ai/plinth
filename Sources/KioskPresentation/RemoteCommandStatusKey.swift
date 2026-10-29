import KioskCore

extension Presenters {
  public static func remoteCommandStatusKey(_ props: RemoteManagementProps) -> String? {
    switch props.statusPhase {
    case .idle: nil
    case .sending: "Sending request"
    case .waiting: "Waiting for device"
    case .accepted: "Accepted by device"
    case .applying: "Changing exhibition"
    case .processed:
      props.statusIsAutomaticRefresh
        ? "Status checked"
        : (props.lastCommandWasSave
          ? "Saved on device"
          : props.lastExhibitionAction == .stop
            ? "Exhibition stopped"
            : props.lastExhibitionAction != nil
              ? "Page loaded on device"
              : "Processed on device")
    case .rejected: remoteRejectionKey(props.statusRejection)
    case .failed: "Could not send request"
    case .unknown: "Result unknown"
    }
  }

  private static func remoteRejectionKey(_ reason: RemoteCommandRejection?) -> String {
    switch reason {
    case .notAuthorized: "Access denied"
    case .expired: "Result unknown"
    case .duplicate: "Request already handled"
    case .busy: "Device busy"
    case .invalidState: "Operation unavailable"
    case .storageFailed: "Could not save on device"
    case .revisionConflict: "Settings changed on device"
    case .draftConflict: "Unsaved changes on device"
    case .invalidProfile: "Invalid settings"
    case .outputUnavailable: "Output unavailable on device"
    case .webLoadFailed: "Page failed to load on device"
    case nil: "Request rejected"
    }
  }

}
