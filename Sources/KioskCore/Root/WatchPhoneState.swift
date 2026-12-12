import Foundation

public struct WatchPhoneState: Equatable, Sendable {
  public var operation: OperationToken?
  public var active = false
  public var reachable = false
  public var snapshot = WatchPhoneSnapshot(sessionID: UUID())
  public var seenRequests: [UUID: Date] = [:]
  public var outgoing: WatchRequest?
  public var accountIdentifier: String?
  public var directorySession: OperationToken?
  public var commandOperation: OperationToken?
  public var commandDeadlineOperation: OperationToken?
  public var commandDeadline: Double?
  public init() {}
}
