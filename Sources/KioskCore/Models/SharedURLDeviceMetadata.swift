import Foundation

public struct SharedURLDeviceMetadata: Equatable, Sendable {
  public let name: String
  public let profileModifiedAt: Date?
  public init(name: String, profileModifiedAt: Date?) {
    self.name = name
    self.profileModifiedAt = profileModifiedAt
  }
}
