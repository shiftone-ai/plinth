import KioskCore

public struct SharedURLTransferProps: Equatable, Sendable {
  public let url: String?
  public let working: Bool
  public let replacementRequired: Bool
  public let ready: Bool
  public let failure: SharedURLIntakeFailure?
}

extension Presenters {
  public static func sharedURLTransfer(_ state: RootState) -> SharedURLTransferProps {
    let intake = state.sharedURL
    let stagingURL: String? = {
      if case .stage(let request, _) = intake.operationKind { return request.url }
      return nil
    }()
    return SharedURLTransferProps(
      url: intake.request?.url ?? stagingURL, working: intake.operation != nil,
      replacementRequired: intake.replacementID != nil,
      ready: intake.request != nil && intake.operation == nil && intake.replacementID == nil
        && intake.failure == nil,
      failure: intake.failure)
  }
}
