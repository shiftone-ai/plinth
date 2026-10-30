import CloudKit
import Foundation
import KioskCore

extension RemoteDirectoryCloudSync {
  /// A Watch operation is saved once. It is never added to CKSyncEngine's pending queue.
  public func sendImmediateCommand(
    target: RemotePeerGrant, command: RemoteCommandPayload,
    requestID: UUID, expiresAt: Date,
    operation: OperationToken
  ) async throws {
    let requestedAccount = target.accountIdentifier
    guard let session, let installation, let identity,
      accountIdentifier == requestedAccount,
      installation.approvedTargets[target.id] == target,
      !installation.hiddenTargetIDs.contains(target.id),
      case .available(let checkedAccount) = await accountAvailability(),
      checkedAccount == requestedAccount,
      self.session == session,
      self.installation?.approvedTargets[target.id] == target,
      self.installation?.hiddenTargetIDs.contains(target.id) == false
    else { throw Failure.accountChanged }
    try Task.checkCancellation()
    let remaining = expiresAt.timeIntervalSinceNow
    guard remaining.isFinite, remaining > 0, remaining <= 30 else { throw Failure.invalidMessage }
    let header = RemoteMessageHeader(
      kind: .command, accountIdentifier: requestedAccount,
      senderID: installation.id, recipientID: target.id,
      requestID: requestID, expiresAt: Int64(expiresAt.timeIntervalSince1970))
    let sealed = try RemoteMessageCrypto.seal(
      JSONEncoder().encode(command), header: header, sender: identity,
      recipientAgreementPublicKey: target.agreementPublicKey)
    let pending = RemoteOutgoingCloudMessage(
      message: sealed, payloadData: try JSONEncoder().encode(sealed),
      announcedSigningPublicKey: nil, command: nil)
    let record = Self.messageRecord(
      id: CKRecord.ID(recordName: "message-\(UUID().uuidString)", zoneID: Self.zoneID),
      pending: pending)
    let database = CKContainer(identifier: containerIdentifier).privateCloudDatabase
    _ = try await database.save(record)
    try Task.checkCancellation()
    guard self.session == session, accountIdentifier == requestedAccount else {
      throw Failure.accountChanged
    }
    await sendEvent(.remoteCommandCloudSaved(operation, requestID))
  }
}
