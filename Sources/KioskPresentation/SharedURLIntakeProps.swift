import Foundation
import KioskCore

public struct SharedURLIntakeProps: Equatable, Sendable {
  public struct Item: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let position: Int
    public let url: String
  }
  public let presented: Bool
  public let reviewingExistingDraft: Bool
  public let url: String?
  public let replacementRequired: Bool
  public let working: Bool
  public let failure: SharedURLIntakeFailure?
  public let needsAuthentication: Bool
  public let targets: [RemoteDevice]
  public let target: SharedURLTarget?
  public let targetChangePending: Bool
  public let targetName: String
  public let updatedAt: Date?
  public let items: [Item]
  public let itemID: UUID?
  public let hasUnsavedDraft: Bool
  public let canReadRemoteSettings: Bool
  public let remoteSettingsReady: Bool
  public let remoteStatusKey: String?
  public let canApply: Bool
}

public enum SharedURLIntent: Sendable {
  case cancel, confirmReplacement
  case chooseTarget(SharedURLTarget)
  case chooseItem(UUID)
  case readRemoteSettings, reviewExistingDraft, resumeReview, apply
  case confirmTargetChange, cancelTargetChange
}

extension Presenters {
  public static func sharedURLIntake(
    _ root: RootState, _ administration: AdministrationState, now: Double
  ) -> SharedURLIntakeProps {
    let state = root.sharedURL
    let remote = remoteManagement(root)
    let targets = remote.devices.filter { remote.pairedDeviceIDs.contains($0.id) }
    let profile = RootMediator.sharedURLTargetProfile(root)
    let isRemote: Bool
    let targetID: UUID?
    let name: String
    let date: Date?
    switch state.target {
    case .otherDevice(let id):
      isRemote = true
      targetID = id
      let device = targets.first { $0.id == id }
      name = device?.name ?? ""
      date = device?.updatedAt
    case .thisDevice, nil:
      isRemote = false
      targetID = nil
      name = state.localDeviceName
      date = state.localProfileModifiedAt
    }
    let items =
      profile?.items.enumerated().compactMap { index, item in
        item.kind == .web
          ? SharedURLIntakeProps.Item(id: item.id, position: index + 1, url: item.content) : nil
      } ?? []
    let hasUnsaved =
      isRemote ? root.remote.editing?.hasChanges == true : administration.hasUnsavedDraft
    let remoteReady =
      !isRemote
      || (root.remote.selectedDeviceID == targetID && remote.canEditStartURL)
    let remoteStatusKey: String?
    if isRemote, root.remote.selectedDeviceID == targetID {
      remoteStatusKey =
        remote.statusPhase == .processed && profile == nil
        ? "This configuration has no Web page to replace." : remoteCommandStatusKey(remote)
    } else {
      remoteStatusKey = nil
    }
    let stagingURL: String? = {
      if case .stage(let request, _) = state.operationKind { return request.url }
      return nil
    }()
    let eligibleMode = ![.bootstrapping, .unlocking, .leavingKiosk, .terminating].contains(
      root.mode)
    return SharedURLIntakeProps(
      presented: eligibleMode
        && (state.request != nil || stagingURL != nil
          || (state.failure != nil && root.mode == .administration)),
      reviewingExistingDraft: state.reviewingExistingDraft, url: state.request?.url ?? stagingURL,
      replacementRequired: state.replacementID != nil, working: state.operation != nil,
      failure: state.failure, needsAuthentication: root.mode != .administration,
      targets: root.mode == .administration ? targets : [], target: state.target,
      targetChangePending: state.targetChangePending,
      targetName: name, updatedAt: date, items: items, itemID: state.itemID,
      hasUnsavedDraft: hasUnsaved,
      canReadRemoteSettings: isRemote && root.mode == .administration
        && root.remote.editing?.hasChanges != true && root.remote.sessionOperation != nil
        && ![.sending, .waiting, .accepted, .applying].contains(
          root.remote.outgoingCommand?.phase ?? .idle),
      remoteSettingsReady: remoteReady,
      remoteStatusKey: remoteStatusKey,
      canApply: state.isCurrent(at: now) && !state.targetChangePending
        && root.mode == .administration
        && root.saveOperation == nil
        && root.credentialOperation == nil && root.biometricOperation == nil && !hasUnsaved
        && remoteReady && items.contains { $0.id == state.itemID })
  }
}
