import Foundation
import KioskCore

extension RemoteDirectoryCloudSync {
  public func setDeviceHidden(
    _ id: UUID, hidden: Bool, accountIdentifier requestedAccount: String
  ) throws -> RemoteInstallation {
    guard let current = installation, current.lastAccountIdentifier == requestedAccount,
      accountIdentifier == requestedAccount
    else { throw Failure.accountChanged }
    var updated = current
    if hidden { updated.hiddenTargetIDs.insert(id) } else { updated.hiddenTargetIDs.remove(id) }
    try persistMutation(&updated)
    return updated
  }
}
