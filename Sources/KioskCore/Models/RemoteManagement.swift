import Foundation

/// Device-local preferences. The installation ID is never copied through the settings catalog.
public struct RemoteInstallation: Codable, Equatable, Sendable {
  public let id: UUID
  public var enabledAccountIdentifier: String?
  public var lastAccountIdentifier: String?
  public var approvedControllers: [UUID: RemotePeerGrant]
  public var approvedTargets: [UUID: RemotePeerGrant]
  public var hiddenTargetIDs: Set<UUID>
  public var processedRequestExpirations: [UUID: Int64]
  public var mutationRevision: UInt64

  public init(
    id: UUID, enabledAccountIdentifier: String? = nil,
    lastAccountIdentifier: String? = nil,
    approvedControllers: [UUID: RemotePeerGrant] = [:],
    approvedTargets: [UUID: RemotePeerGrant] = [:], hiddenTargetIDs: Set<UUID> = [],
    processedRequestExpirations: [UUID: Int64] = [:], mutationRevision: UInt64 = 0
  ) {
    self.id = id
    self.enabledAccountIdentifier = enabledAccountIdentifier
    self.lastAccountIdentifier = lastAccountIdentifier
    self.approvedControllers = approvedControllers
    self.approvedTargets = approvedTargets
    self.hiddenTargetIDs = hiddenTargetIDs
    self.processedRequestExpirations = processedRequestExpirations
    self.mutationRevision = mutationRevision
  }

  private enum CodingKeys: String, CodingKey {
    case id, enabledAccountIdentifier
    case lastAccountIdentifier, approvedControllers, approvedTargets
    case processedRequestExpirations, mutationRevision, hiddenTargetIDs
  }

  public init(from decoder: Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    id = try fields.decode(UUID.self, forKey: .id)
    enabledAccountIdentifier = try fields.decodeIfPresent(
      String.self, forKey: .enabledAccountIdentifier)
    lastAccountIdentifier = try fields.decodeIfPresent(
      String.self, forKey: .lastAccountIdentifier)
    approvedControllers =
      try fields.decodeIfPresent(
        [UUID: RemotePeerGrant].self, forKey: .approvedControllers) ?? [:]
    approvedTargets =
      try fields.decodeIfPresent(
        [UUID: RemotePeerGrant].self, forKey: .approvedTargets) ?? [:]
    hiddenTargetIDs = try fields.decodeIfPresent(Set<UUID>.self, forKey: .hiddenTargetIDs) ?? []
    processedRequestExpirations =
      try fields.decodeIfPresent(
        [UUID: Int64].self, forKey: .processedRequestExpirations) ?? [:]
    mutationRevision = try fields.decodeIfPresent(UInt64.self, forKey: .mutationRevision) ?? 0
  }

  public mutating func reconcileAccount(_ availability: RemoteAccountAvailability) {
    switch availability {
    case .available(let accountIdentifier):
      let previousAccount =
        lastAccountIdentifier ?? enabledAccountIdentifier
        ?? approvedControllers.values.first?.accountIdentifier
        ?? approvedTargets.values.first?.accountIdentifier
      if let previousAccount, previousAccount != accountIdentifier {
        enabledAccountIdentifier = nil
        approvedControllers = [:]
        approvedTargets = [:]
        hiddenTargetIDs = []
        processedRequestExpirations = [:]
      }
      lastAccountIdentifier = accountIdentifier
    case .unavailable:
      enabledAccountIdentifier = nil
      approvedControllers = [:]
      approvedTargets = [:]
      hiddenTargetIDs = []
      processedRequestExpirations = [:]
      lastAccountIdentifier = nil
    case .transient, .unsupported: break
    }
  }

  public mutating func disableRemoteManagement() {
    enabledAccountIdentifier = nil
    approvedControllers = [:]
  }

}

public struct RemotePeerGrant: Codable, Equatable, Sendable, Identifiable {
  public let id: UUID
  public let name: String
  public let accountIdentifier: String
  public let signingPublicKey: Data
  public let agreementPublicKey: Data
  public let approvedAt: Date

  public init(
    id: UUID, name: String, accountIdentifier: String,
    signingPublicKey: Data, agreementPublicKey: Data, approvedAt: Date
  ) {
    self.id = id
    self.name = name
    self.accountIdentifier = accountIdentifier
    self.signingPublicKey = signingPublicKey
    self.agreementPublicKey = agreementPublicKey
    self.approvedAt = approvedAt
  }
}

public enum RemoteDevicePlatform: String, Codable, Equatable, Sendable {
  case mac, ipad, iphone
}

/// Public discovery data only. Settings, credentials, and operation results use separate records.
public struct RemoteDevice: Codable, Equatable, Identifiable, Sendable {
  public let id: UUID
  public let name: String
  public let platform: RemoteDevicePlatform
  public let updatedAt: Date
  public let signingPublicKey: Data?
  public let agreementPublicKey: Data?

  public init(
    id: UUID, name: String, platform: RemoteDevicePlatform, updatedAt: Date,
    signingPublicKey: Data? = nil, agreementPublicKey: Data? = nil
  ) {
    self.id = id
    self.name = name
    self.platform = platform
    self.updatedAt = updatedAt
    self.signingPublicKey = signingPublicKey
    self.agreementPublicKey = agreementPublicKey
  }
}

public enum RemoteAccountAvailability: Equatable, Sendable {
  case available(String)
  case unavailable, transient, unsupported
}

public struct RemoteAccountCheck: Equatable, Sendable {
  public let availability: RemoteAccountAvailability
  public let installation: RemoteInstallation

  public init(availability: RemoteAccountAvailability, installation: RemoteInstallation) {
    self.availability = availability
    self.installation = installation
  }
}

public enum RemoteDirectoryStatus: Equatable, Sendable {
  case checking, ready, signInRequired, cloudUnavailable, offline, failed
}

public enum RemoteManagementTab: Hashable, Sendable {
  case thisDevice, otherDevices
}

public struct RemoteManagementState: Equatable, Sendable {
  public var installation: RemoteInstallation?
  public var accountIdentifier: String?
  public var devices: [RemoteDevice] = []
  public var status: RemoteDirectoryStatus = .checking
  public var selectedTab: RemoteManagementTab = .thisDevice
  public var selectedDeviceID: UUID?
  public var loadOperation: OperationToken?
  public var accountOperation: OperationToken?
  public var sessionOperation: OperationToken?
  public var preferenceOperation: OperationToken?
  public var preferenceFailed = false
  public var disableConfirmationPending = false
  public var pairing = RemotePairingState()
  public var outgoingCommand: RemoteOutgoingCommand?
  public var lastUnknownCommand: RemoteOutgoingCommand?
  public var outgoingCommandOperation: OperationToken?
  public var outgoingCommandDeadlineOperation: OperationToken?
  public var selectedSnapshot: RemoteStatusSnapshot?
  public var editing: RemoteEditingState?
  public var incomingCommand: RemoteCommandRequest?
  public var commandClaimOperation: OperationToken?
  public var commandResultOperation: OperationToken?
  public var remoteSaveOperation: OperationToken?
  public var exhibitionReviewAction: RemoteExhibitionAction?
  public var pendingExhibitionAction: RemoteExhibitionAction?

  public init() {}

  public var enabled: Bool {
    installation?.enabledAccountIdentifier != nil
      && installation?.enabledAccountIdentifier == accountIdentifier
  }

  public mutating func acceptInstallation(_ returned: RemoteInstallation) {
    guard let current = installation else {
      installation = returned
      return
    }
    guard current.id == returned.id,
      returned.mutationRevision >= current.mutationRevision
    else { return }
    installation = returned
  }
}
