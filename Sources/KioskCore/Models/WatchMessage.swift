import Foundation

/// The paired Watch receives no profile, URLs, account identifiers, or credentials.
public struct WatchDevice: Codable, Equatable, Identifiable, Sendable {
  public let id: UUID
  public let name: String
  public init(id: UUID, name: String) {
    self.id = id
    self.name = name
  }
}

public enum WatchExhibitionMode: String, Codable, Sendable {
  case exhibiting, paused, preparing, stopped, fault
}

public struct WatchExhibitionStatus: Codable, Equatable, Sendable {
  public let mode: WatchExhibitionMode
  public let reportedAt: Date
  public init(mode: WatchExhibitionMode, reportedAt: Date) {
    self.mode = mode
    self.reportedAt = reportedAt
  }
  public func isCurrent(at now: Date) -> Bool {
    now.timeIntervalSince(reportedAt) >= -2 && now.timeIntervalSince(reportedAt) < 120
  }
}

public enum WatchRequestKind: String, Codable, Sendable {
  case select, refresh, restart, stop, resume
  public var exhibitionAction: RemoteExhibitionAction? {
    switch self {
    case .select, .refresh: nil
    case .restart: .restart
    case .stop: .stop
    case .resume: .resume
    }
  }
}

public struct WatchRequest: Codable, Equatable, Sendable {
  public let version: Int
  public let id: UUID
  public let selectionID: UUID
  public let targetID: UUID?
  public let kind: WatchRequestKind
  public let createdAt: Date
  public let expiresAt: Date
  public init(
    id: UUID = UUID(), selectionID: UUID, targetID: UUID?, kind: WatchRequestKind,
    createdAt: Date, expiresAt: Date? = nil
  ) {
    version = 1
    self.id = id
    self.selectionID = selectionID
    self.targetID = targetID
    self.kind = kind
    self.createdAt = createdAt
    self.expiresAt = expiresAt ?? createdAt.addingTimeInterval(30)
  }
  public func isCurrent(at now: Date) -> Bool {
    let lifetime = expiresAt.timeIntervalSince(createdAt)
    return version == 1 && createdAt.timeIntervalSince1970.isFinite && lifetime.isFinite
      && lifetime > 0 && lifetime <= 30 && now < expiresAt
      && now.timeIntervalSince(createdAt) >= -2
  }
}

public enum WatchCommandPhase: String, Codable, Sendable {
  case requested, sent, accepted, applying, processed, rejected, unknown
}

public struct WatchCommandProgress: Codable, Equatable, Sendable {
  public let requestID: UUID
  public let kind: WatchRequestKind
  public var phase: WatchCommandPhase
  public var rejection: RemoteCommandRejection?
  public init(
    requestID: UUID, kind: WatchRequestKind, phase: WatchCommandPhase,
    rejection: RemoteCommandRejection? = nil
  ) {
    self.requestID = requestID
    self.kind = kind
    self.phase = phase
    self.rejection = rejection
  }
  public var pending: Bool { [.requested, .sent, .accepted, .applying].contains(phase) }
}

public struct WatchPhoneSnapshot: Codable, Equatable, Sendable {
  public let sessionID: UUID
  public var revision: UInt64
  public var devices: [WatchDevice]
  public var cloudAvailable: Bool
  public var selectionID: UUID?
  public var targetID: UUID?
  public var status: WatchExhibitionStatus?
  public var progress: WatchCommandProgress?
  public init(
    sessionID: UUID, revision: UInt64 = 0, devices: [WatchDevice] = [],
    cloudAvailable: Bool = false, selectionID: UUID? = nil, targetID: UUID? = nil,
    status: WatchExhibitionStatus? = nil, progress: WatchCommandProgress? = nil
  ) {
    self.sessionID = sessionID
    self.revision = revision
    self.devices = devices
    self.cloudAvailable = cloudAvailable
    self.selectionID = selectionID
    self.targetID = targetID
    self.status = status
    self.progress = progress
  }
}

public enum WatchPhoneReply: Codable, Equatable, Sendable {
  case accepted(requestID: UUID, snapshot: WatchPhoneSnapshot)
  case rejected(requestID: UUID, reason: RemoteCommandRejection)
  case unavailable
}
