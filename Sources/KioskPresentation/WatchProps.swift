import Foundation
import KioskCore

public struct WatchProps: Equatable, Sendable {
  public let devices: [WatchDevice]
  public let selectedID: UUID?
  public let selectedName: String?
  public let stateKey: String?
  public let reportedAt: Date?
  public let warningKey: String?
  public let progressKey: String?
  public let waiting: Bool
  public let canRefresh: Bool
  public let operations: [WatchRequestKind]
  public let enabledOperations: Set<WatchRequestKind>
  public let review: WatchRequestKind?
}

extension Presenters {
  public static func watch(_ state: WatchClientState) -> WatchProps {
    let status = state.selectedStatus
    let operations: [WatchRequestKind]
    switch status?.mode {
    case .exhibiting: operations = [.restart, .stop]
    case .paused: operations = [.resume]
    default: operations = []
    }
    return WatchProps(
      devices: state.snapshot?.devices ?? [], selectedID: state.selectedID,
      selectedName: state.snapshot?.devices.first(where: { $0.id == state.selectedID })?.name,
      stateKey: status.map { watchModeKey($0.mode) }, reportedAt: status?.reportedAt,
      warningKey: watchWarningKey(state), progressKey: watchProgressKey(state),
      waiting: state.pendingRequest != nil || state.selectedProgress?.pending == true,
      canRefresh: state.canRefresh, operations: operations,
      enabledOperations: Set(operations.filter { state.canPerform($0) }), review: state.review)
  }

  private static func watchModeKey(_ mode: WatchExhibitionMode) -> String {
    switch mode {
    case .exhibiting: "Exhibiting"
    case .paused: "Exhibition paused"
    case .preparing: "Changing exhibition"
    case .stopped: "Exhibition stopped"
    case .fault: "Exhibition unavailable"
    }
  }
  private static func watchWarningKey(_ state: WatchClientState) -> String? {
    if !state.connectionActive || !state.reachable { return "iPhone unavailable" }
    if let failure = state.failure {
      switch failure {
      case .phoneUnavailable: return "iPhone unavailable"
      case .resultUnknown: return "Result unknown"
      case .rejected(let reason): return remoteRejectionKey(reason)
      }
    }
    if state.snapshot?.cloudAvailable == false { return "iCloud unavailable" }
    if let status = state.selectedStatus, !status.isCurrent(at: state.now) {
      return "Status is out of date"
    }
    return nil
  }
  private static func watchProgressKey(_ state: WatchClientState) -> String? {
    if state.requestOperation != nil { return "Requesting iPhone" }
    guard let progress = state.selectedProgress else { return nil }
    switch progress.phase {
    case .requested: return "Requested from iPhone"
    case .sent: return "Sent to device"
    case .accepted: return "Accepted by device"
    case .applying: return "Changing exhibition"
    case .processed:
      switch progress.kind {
      case .select, .refresh: return nil
      case .stop: return "Exhibition paused"
      case .restart: return "Exhibition restarted"
      case .resume: return "Exhibition resumed"
      }
    case .rejected: return remoteRejectionKey(progress.rejection)
    case .unknown: return "Result unknown"
    }
  }
}
