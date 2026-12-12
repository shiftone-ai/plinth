import Foundation

public enum SharedURLTarget: Equatable, Sendable {
  case thisDevice
  case otherDevice(UUID)
}

public enum SharedURLIntakeFailure: Equatable, Sendable {
  case input(SharedURLInputFailure)
  case storage, expired, accessChanged
}

public enum SharedURLInboxOperation: Equatable, Sendable {
  case read
  case stage(SharedURLRequest, replacing: UUID?)
}

public struct SharedURLIntakeState: Equatable, Sendable {
  public var request: SharedURLRequest?
  public var replacementID: UUID?
  public var operation: OperationToken?
  public var operationKind: SharedURLInboxOperation?
  public var expiryOperation: OperationToken?
  public var deadline: Double?
  public var target: SharedURLTarget?
  public var targetChangePending = false
  public var itemID: UUID?
  public var reviewingExistingDraft = false
  public var failure: SharedURLIntakeFailure?
  public var localDeviceName = ""
  public var localProfileModifiedAt: Date?
  public var cleanupIDs: Set<UUID> = []
  public init() {}

  public func isCurrent(at now: Double) -> Bool {
    request != nil && replacementID == nil && operation == nil && failure == nil
      && (deadline ?? 0) > now
  }
}
