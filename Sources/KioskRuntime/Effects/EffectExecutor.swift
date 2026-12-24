import KioskCore
import KioskRuntimeSupport

@MainActor
public final class EffectExecutor: EffectExecuting {
  public var resultSink: (@MainActor (Event, NodeID) -> Void)?
  public let registry = EffectTaskRegistry<Event>()
  private let port: any EffectPort
  public init(port: any EffectPort) { self.port = port }

  public func execute(_ effect: Effect) {
    if case .confineNativePointer(let point) = effect.kind {
      if let event = port.confinePointer(point) { resultSink?(event, .platform) }
      return
    }
    if case .releaseExternalPointer = effect.kind {
      // Release is synchronous in the owning adapter; it must not replace the unlock timer's task.
      port.releasePointer()
      return
    }
    if case .stopWebServer = effect.kind {
      port.stopWebServer()
      return
    }
    if case .cancelOperation(let token) = effect.kind {
      registry.cancel(token)
      port.cancel(token)
      return
    }
    let source: NodeID
    switch effect.kind {
    case .observeWatchConnectivity, .publishWatchSnapshot, .replyToWatch:
      source = .watchConnectivity
    case .readSharedURL, .stageSharedURL, .removeSharedURL:
      source = .sharedURLInbox
    case .applyPresentation, .applyMacDisplayWaitingPresentation, .releasePresentation,
      .reactivateApplication, .prepareExternalScene,
      .captureExternalPointer, .openInformationPage, .loginItem, .requestMediaCaptureAccess:
      source = .platform
    case .refreshMacPresentation:
      port.refreshMacPresentation()
      return
    case .setIdleSleepPolicy(let policy):
      port.setIdleSleepPolicy(policy)
      return
    case .releaseExternalPointer, .confineNativePointer: return
    case .createSurface, .releaseSurface, .load, .loadItem, .controlExternalWeb,
      .beginVideoSequence, .preloadItem:
      source = .webSurface
    case .scheduleIdle, .scheduleRetry, .scheduleItem, .scheduleUnlockTimeout,
      .scheduleDisplayRecovery, .scheduleItemLoad,
      .scheduleRemotePairingDeadline, .scheduleRemotePairingCodeExpiry,
      .scheduleRemoteCommandDeadline, .scheduleSharedURLExpiry:
      source = .idleClock
    case .verifyPasscode, .configurePasscode, .readBiometricStatus, .changeBiometricUnlock,
      .performBiometricUnlock:
      source = .credentials
    case .saveProfile, .recoverProfile, .bootstrap: source = .profileRepository
    case .loadCatalog, .recoverCatalog, .saveCatalog, .prepareCatalogExport,
      .importCatalogFile:
      source = .catalogRepository
    case .observeCatalogCloudEvents, .checkCatalogAccount, .checkCatalogAccountAfterStopping,
      .startCatalogCloudSync, .stopCatalogCloudSync,
      .publishCatalogChanges:
      source = .cloudCatalog
    case .observeRemoteCloudEvents, .loadRemoteConfiguration, .checkRemoteAccount,
      .startRemoteDirectory,
      .stopRemoteDirectory, .refreshRemoteDirectory, .setRemoteEnabled, .setRemoteDeviceHidden,
      .generateRemotePairingCode, .sendRemotePairingRequest,
      .respondToRemotePairing, .saveRemoteTargetGrant, .revokeRemoteController,
      .sendRemoteCommand, .sendWatchRemoteCommand, .claimRemoteCommand, .sendRemoteCommandResult,
      .rejectRemoteCommand, .reportRemoteCommandProgress:
      source = .cloudRemote
    case .startWebServer: source = .webAdministration
    case .stopWebServer: return
    case .cancelOperation: return
    }
    registry.start(
      effect.token, operation: { [port] in await port.events(for: effect) },
      completion: { [weak self] event in self?.resultSink?(event, source) })
  }

  public func stop() {
    registry.cancelAll()
    resultSink = nil
    port.stop()
  }
}
