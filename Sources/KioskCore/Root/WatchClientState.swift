import Foundation

public enum WatchClientFailure: Equatable, Sendable {
  case phoneUnavailable, resultUnknown
  case rejected(RemoteCommandRejection)
}

public struct WatchClientState: Equatable, Sendable {
  public var active = false
  public var connectionActive = false
  public var reachable = false
  public var observation: OperationToken?
  public var selectedID: UUID?
  public var selectionID = UUID()
  public var snapshot: WatchPhoneSnapshot?
  public var pendingRequest: WatchRequest?
  public var requestOperation: OperationToken?
  public var deadlineOperation: OperationToken?
  public var tickOperation: OperationToken?
  public var review: WatchRequestKind?
  public var failure: WatchClientFailure?
  public var now: Date = .distantPast
  public init() {}

  public var selectedStatus: WatchExhibitionStatus? {
    guard snapshot?.selectionID == selectionID, snapshot?.targetID == selectedID,
      let id = selectedID, snapshot?.devices.contains(where: { $0.id == id }) == true
    else { return nil }
    return snapshot?.status
  }
  public var selectedProgress: WatchCommandProgress? {
    guard snapshot?.selectionID == selectionID, snapshot?.targetID == selectedID else { return nil }
    return snapshot?.progress
  }
  public var canRefresh: Bool {
    active && connectionActive && reachable && pendingRequest == nil
      && (selectedProgress?.pending != true || failure != nil)
  }
  public func canPerform(_ kind: WatchRequestKind) -> Bool {
    guard canRefresh, snapshot?.cloudAvailable == true, failure == nil,
      selectedProgress?.phase == .processed,
      let status = selectedStatus, status.isCurrent(at: now)
    else { return false }
    switch kind {
    case .restart, .stop: return status.mode == .exhibiting
    case .resume: return status.mode == .paused
    case .select, .refresh: return false
    }
  }
}

public enum WatchClientEvent: Equatable, Sendable {
  case start
  case activeChanged(Bool)
  case connectionChanged(OperationToken, active: Bool, reachable: Bool)
  case selected(UUID?)
  case refresh
  case review(WatchRequestKind)
  case cancelReview
  case perform(WatchRequestKind)
  case reply(OperationToken, requestID: UUID, WatchPhoneReply)
  case context(OperationToken, WatchPhoneSnapshot)
  case sendFailed(OperationToken, requestID: UUID)
  case deadline(OperationToken, requestID: UUID)
  case tick(OperationToken)
}

public struct WatchClientEffect: Equatable, Sendable {
  public enum Kind: Equatable, Sendable {
    case observe
    case send(WatchRequest)
    case deadline(Date, requestID: UUID)
    case tick(Date)
    case cancel(OperationToken)
  }
  public let token: OperationToken
  public let kind: Kind
  public init(_ token: OperationToken, _ kind: Kind) {
    self.token = token
    self.kind = kind
  }
}

public struct WatchClientTransition: Equatable, Sendable {
  public var state: WatchClientState
  public var effects: [WatchClientEffect]
  public init(_ state: WatchClientState, effects: [WatchClientEffect] = []) {
    self.state = state
    self.effects = effects
  }
}
