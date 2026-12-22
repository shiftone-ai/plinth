import Foundation
import KioskCore

public enum Presenters {
  public static func remoteManagement(_ root: RootState) -> RemoteManagementProps {
    let selected = root.remote.devices.first { $0.id == root.remote.selectedDeviceID }
    let grant = selected.flatMap { root.remote.installation?.approvedTargets[$0.id] }
    let paired =
      grant != nil && grant?.accountIdentifier == root.remote.accountIdentifier
      && grant?.signingPublicKey == selected?.signingPublicKey
      && grant?.agreementPublicKey == selected?.agreementPublicKey
    let outgoing = root.remote.pairing.outgoing
    let canManageAccess =
      root.mode == .administration && root.administratorSession
      && root.remote.enabled
    let pairedIDs = Set(
      root.remote.devices.compactMap { device -> UUID? in
        guard let grant = root.remote.installation?.approvedTargets[device.id],
          grant.accountIdentifier == root.remote.accountIdentifier,
          grant.signingPublicKey == device.signingPublicKey,
          grant.agreementPublicKey == device.agreementPublicKey
        else { return nil }
        return device.id
      })
    return RemoteManagementProps(
      accountStatus: root.remote.status,
      selectedTab: root.remote.selectedTab,
      selectedDeviceID: root.remote.selectedDeviceID,
      devices: root.remote.devices.filter {
        root.remote.installation?.hiddenTargetIDs.contains($0.id) != true
      },
      hiddenDevices: root.remote.devices.filter {
        root.remote.installation?.hiddenTargetIDs.contains($0.id) == true
      },
      canChangeDeviceVisibility: root.mode == .administration
        && root.remote.preferenceOperation == nil && root.remote.editing?.hasChanges != true
        && ![.sending, .waiting, .accepted, .applying].contains(
          root.remote.outgoingCommand?.phase ?? .idle),
      canRefresh: root.remote.sessionOperation != nil
        || (root.remote.installation != nil && root.remote.accountOperation == nil),
      thisDeviceEnabled: root.remote.enabled,
      canChangeThisDevice: root.mode == .administration && root.credentialsConfigured
        && root.administratorSession && root.remote.accountIdentifier != nil
        && root.remote.installation != nil && root.remote.preferenceOperation == nil
        && (root.mobileDisplays != nil || root.remote.pairing.approvalOperation == nil),
      disableConfirmationPending: root.remote.disableConfirmationPending,
      changingPreference: root.remote.preferenceOperation != nil,
      preferenceFailed: root.remote.preferenceFailed,
      canGeneratePairingCode: canManageAccess
        && root.remote.pairing.codeOperation == nil,
      pairingCode: canManageAccess ? root.remote.pairing.code?.value : nil,
      incomingPairingName: canManageAccess ? root.remote.pairing.incoming?.name : nil,
      pairingApprovalPending: root.remote.pairing.approvalOperation != nil,
      approvedControllers: (root.remote.installation.map {
        Array($0.approvedControllers.values)
      } ?? [])
      .filter { $0.accountIdentifier == root.remote.accountIdentifier }
      .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending },
      canRevokeController: canManageAccess
        && root.remote.pairing.revocationOperation == nil,
      selectedDevicePaired: paired,
      pairingInput: root.remote.pairing.input,
      canRequestPairing: selected != nil
        && selected?.signingPublicKey?.count == 32
        && selected?.agreementPublicKey?.count == 32
        && root.remote.pairing.input.utf8.count == 8
        && root.remote.status == .ready
        && ![.sending, .awaitingApproval, .storingApproval]
          .contains(outgoing?.phase ?? .idle),
      pairingPhase: outgoing?.target.id == selected?.id
        ? outgoing?.phase ?? .idle : .idle,
      pairedDeviceIDs: pairedIDs,
      selectedSnapshot: selected.map { pairedIDs.contains($0.id) } == true
        ? root.remote.selectedSnapshot : nil,
      statusPhase: root.remote.outgoingCommand?.targetID == selected?.id
        ? root.remote.outgoingCommand?.phase ?? .idle : .idle,
      unknownResultBeforeRefresh:
        root.remote.lastUnknownCommand?.targetID == selected?.id,
      statusIsAutomaticRefresh:
        root.remote.outgoingCommand?.targetID == selected?.id
        && root.remote.outgoingCommand?.automaticStatusRefresh == true,
      statusRejection: root.remote.outgoingCommand?.targetID == selected?.id
        ? root.remote.outgoingCommand?.outcome.flatMap {
          if case .rejected(let reason) = $0 { return reason }
          return nil
        } : nil,
      canRefreshStatus: paired && root.remote.sessionOperation != nil
        && ![.sending, .waiting, .accepted, .applying].contains(
          root.remote.outgoingCommand?.phase ?? .idle),
      canEditStartURL: paired && root.remote.selectedSnapshot?.savedProfile != nil
        && root.remote.outgoingCommand?.phase == .processed,
      editing: root.remote.editing?.targetID == selected?.id ? root.remote.editing : nil,
      editingItems: root.remote.editing?.targetID == selected?.id
        ? root.remote.editing.map { exhibitionItems($0.draft) } ?? [] : [],
      editingAutomaticOrigins: root.remote.editing?.targetID == selected?.id
        ? automaticOrigins(root.remote.editing?.draft.profile) : [],
      canReviewEdit: root.remote.editing?.targetID == selected?.id
        && root.remote.editing?.patch.edits.isEmpty == false
        && root.remote.outgoingCommand?.phase == .processed,
      savingStartURL: root.remote.outgoingCommand.map {
        if case .saveProfile = $0.command {
          return [.sending, .waiting, .accepted, .applying].contains($0.phase)
        }
        return false
      } ?? false,
      lastCommandWasSave: root.remote.outgoingCommand.map {
        if case .saveProfile = $0.command { return true }
        return false
      } ?? false,
      lastExhibitionAction: root.remote.outgoingCommand.flatMap {
        if case .exhibition(let action) = $0.command { return action }
        return nil
      },
      reviewDifferences: root.remote.editing.flatMap { editing -> [CatalogDifference]? in
        guard let base = editing.baseProfile,
          let validated = editing.draft.validatedProfile,
          let selected = CatalogSnapshot(validated)
        else { return nil }
        return CatalogComparison.differences(current: base, selected: selected)
          + CatalogComparison.devicePermissionDifferences(current: base, selected: validated)
      } ?? [],
      availableExhibitionActions: {
        guard paired, root.remote.status == .ready,
          root.remote.sessionOperation != nil,
          ![.sending, .waiting, .accepted, .applying].contains(
            root.remote.outgoingCommand?.phase ?? .idle),
          let mode = root.remote.selectedSnapshot?.mode
        else { return [] }
        switch mode {
        case .administration: return [.start]
        case .exhibiting: return [.restart, .stop]
        case .paused, .safeHold: return [.resume]
        default: return []
        }
      }(),
      exhibitionReviewAction: root.remote.exhibitionReviewAction)
  }

  public static func webAdministration(
    _ root: RootState, _ administration: AdministrationState
  ) -> WebAdministrationProps {
    WebAdministrationProps(
      mode: root.mode, savedProfile: root.savedProfile,
      draft: administration.draft,
      exhibitionItems: administration.draft.map { exhibitionItems($0) } ?? [],
      automaticOrigins: automaticOrigins(administration.draft?.profile),
      savedAutomaticOrigins: automaticOrigins(root.savedProfile),
      saving: administration.saving,
      saveFailed: administration.saveFailed,
      canSave: [.administration, .exhibiting, .paused, .safeHold].contains(root.mode)
        && !administration.saving
        && ProfileRevision.next(after: root.savedProfile?.revision) != nil
        && administration.draft?.profile.hasSameWebAdministrationSettings(as: root.savedProfile)
          == true
        && administration.hasUnsavedDraft && administration.draft?.validatedProfile != nil,
      validationMessages: settingsValidation(root, administration),
      hasUnsavedDraft: administration.hasUnsavedDraft,
      webRestartFailed: root.webRestartFailed,
      waitingForMacDisplay: root.waitingForMacDisplay,
      canResumeExhibition: root.canResumeExhibition,
      loginItemStatus: root.loginItemStatus,
      macDisplays: root.macDisplays,
      mobileOutputAvailable: root.mobileDisplays != nil,
      supportsExternalDisplay: root.mobileDisplays?.supportsExternalDisplay == true,
      externalDisplayModes: root.mobileDisplays?.displayModes ?? [],
      showsExhibitionWindowPreparation:
        root.mobileDisplays?.canPrepareExhibitionWindow == true)
  }

  public static func root(_ state: RootState) -> RootProps {
    RootProps(
      mode: state.mode, showsAdministration: state.mode == .administration,
      showsUnlock: state.mode == .unlocking,
      exhibitionDestination: state.activeProfile?.exhibitionDestination ?? .device,
      externalInputMode: state.activeProfile?.externalInputMode ?? .legacy,
      exhibitionStopReason: state.exhibitionStopReason,
      administrationAvailable: state.mobileDisplays?.deviceAvailable ?? true,
      externalDisplayOnly: state.mobileDisplays?.externalDisplayOnly == true,
      externalDisplayRotation: state.activeProfile?.exhibitionDestination == .externalDisplay
        ? state.activeProfile?.externalDisplayRotation ?? .standard : .standard,
      externalPointer: state.mode == .exhibiting ? state.externalPointer : nil,
      externalAllowsDrag: state.activeProfile?.interaction.allowsDrag == true,
      externalPointerLocked: state.externalPointerLocked,
      showsPointerSetupHelp: state.mode == .safeHold && state.pointerCaptureFailed,
      webManagementConnection: state.webServerRunning
        && state.savedProfile?.webAdministrationEnabled == true
        ? state.webServerURL.flatMap(WebManagementConnectionProps.init(url:))
        : nil,
      showsMacStatusOnRemainingDisplay: showsMacStatusOnRemainingDisplay(state),
      waitingForMacDisplay: state.waitingForMacDisplay)
  }

  private static func showsMacStatusOnRemainingDisplay(_ state: RootState) -> Bool {
    let profile = state.activeProfile ?? state.savedProfile
    guard [.paused, .safeHold].contains(state.mode),
      let displays = state.macDisplays, !displays.isEmpty,
      profile?.macOutput?.mode != .projectionWindow,
      let target = state.activeMacDisplayID ?? profile?.macOutput?.displayID
    else { return false }
    return !displays.contains { $0.id == target }
  }

  public static func settings(_ root: RootState, _ administration: AdministrationState)
    -> SettingsProps
  {
    SettingsProps(
      catalog: catalog(root, administration),
      draft: administration.draft
        ?? ProfileDraft(profile: KioskProfile(startURL: "", navigation: .init(rules: []))),
      exhibitionItems: exhibitionItems(
        administration.draft
          ?? ProfileDraft(profile: KioskProfile(startURL: "", navigation: .init(rules: [])))),
      passcode: administration.passcode,
      credentialsConfigured: root.credentialsConfigured,
      configuringCredential: root.credentialOperation != nil,
      credentialConfigurationFailed: root.credentialConfigurationFailed,
      biometricLabelKey: biometricLabel(root.biometricStatus),
      biometricUnavailableKey: biometricUnavailable(root.biometricStatus),
      biometricEnabled: root.biometricStatus?.enabled == true,
      biometricChanging: root.biometricOperation != nil,
      canChangeBiometric: canChangeBiometric(root),
      biometricChangeFailed: root.biometricChangeFailed,
      biometricEnrollmentChanged: root.biometricEnrollmentChanged,
      saveFailed: administration.saveFailed,
      validationMessages: settingsValidation(root, administration),
      startURL: administration.draft?.profile.startURL ?? "",
      automaticOrigins: automaticOrigins(administration.draft?.profile),
      idleTimeout: administration.draft?.idleTimeoutText ?? "",
      canSave: root.mode == .administration && !administration.saving
        && ProfileRevision.next(after: root.savedProfile?.revision) != nil
        && administration.hasUnsavedDraft && administration.draft?.validatedProfile != nil
        && (!administration.catalogRequiresAvailableOutput
          || administration.draft?.validatedProfile.map(root.canPresent) == true),
      catalogOutputUnavailable: administration.catalogRequiresAvailableOutput
        && administration.draft?.validatedProfile.map { !root.canPresent($0) } == true,
      canStart: root.mode == .administration && root.credentialsConfigured
        && root.savedProfile.map(root.canStartExhibition) == true
        && !administration.hasUnsavedDraft && root.saveOperation == nil
        && root.credentialOperation == nil && root.biometricOperation == nil
        && root.mediaCaptureAccessOperation == nil && root.externalSceneOperation == nil
        && root.savedProfile?.validationIssues.isEmpty == true,
      externalDisplayConnected: root.mobileDisplays?.externalConnected == true,
      externalDisplayReady: root.mobileDisplays?.externalDisplayOnly == true
        && root.mobileDisplays?.externalAvailable == true,
      guidedAccessEnabled: root.guidedAccessEnabled == true,
      saving: administration.saving,
      canPrepareExternalScene: root.mode == .administration
        && root.mobileDisplays?.canPrepareExhibitionWindow == true
        && root.externalSceneOperation == nil,
      externalScenePreparationFailed: root.externalScenePreparationFailed,
      loginItemStatus: root.loginItemStatus,
      macDisplays: root.macDisplays,
      showsExhibitionWindowPreparation: root.mobileDisplays?.canPrepareExhibitionWindow == true,
      supportsExternalDisplay: root.mobileDisplays?.supportsExternalDisplay == true,
      externalDisplayModes: root.mobileDisplays?.displayModes ?? [],
      externalDisplayCurrentMode: root.mobileDisplays?.currentMode,
      webManagementConnection: root.webServerURL.flatMap(WebManagementConnectionProps.init(url:)),
      webServerFailure: root.webServerFailure,
      webServerHasNoLocalURL: root.webServerRunning && root.webServerURL == nil
        && root.savedProfile?.webAdministrationScope == .localNetwork,
      licenseSheetPresented: root.licenseSheetPresented,
      cameraAndMicrophoneStatus: cameraAndMicrophoneStatus(root, administration.draft)
    )
  }

  private static func biometricLabel(_ status: BiometricStatus?) -> String {
    switch status?.availability {
    case .available(.faceID): "Unlock with Face ID"
    case .available(.touchID): "Unlock with Touch ID"
    default: "Biometric unlock"
    }
  }

  private static func biometricUnavailable(_ status: BiometricStatus?) -> String? {
    switch status?.availability {
    case nil: "Checking biometrics"
    case .available: nil
    case .unavailable(.notAvailable): "Biometrics are not available on this device"
    case .unavailable(.notEnrolled): "Set up Face ID or Touch ID on this device first"
    case .unavailable(.lockedOut): "Biometrics are locked. Unlock the device and try again"
    case .unavailable(.passcodeNotSet): "Set a device passcode to use biometrics"
    case .unavailable(.storageUnavailable): "Biometric settings are unavailable"
    case .unavailable(.disconnected): "Touch ID keyboard is disconnected"
    case .unavailable(.notPaired): "Touch ID keyboard is not paired"
    }
  }

  private static func canChangeBiometric(_ root: RootState) -> Bool {
    guard root.mode == .administration, root.credentialsConfigured,
      root.biometricOperation == nil, let status = root.biometricStatus
    else { return false }
    if status.enabled { return true }
    if case .available = status.availability { return true }
    return false
  }

  private static func validationMessage(_ issue: ProfileIssue) -> String {
    switch issue {
    case .unsupportedSchema: "Could not read the settings format"
    case .invalidRevision: "Could not read settings"
    case .invalidNavigationRules: "Check the domain"
    case .homeNotAllowed: "The start URL is not allowed by the navigation rules"
    case .invalidIdleTimeout: "Enter an idle time greater than zero"
    case .invalidRecoveryPolicy: "Check retry count and interval"
    case .invalidDisplayMode: "Check the resolution"
    case .invalidSequence: "Check the exhibition items and durations"
    }
  }

  private static func settingsValidation(_ root: RootState, _ administration: AdministrationState)
    -> [SettingsValidationMessage]
  {
    var messages = (administration.draft?.validationIssues ?? []).map {
      SettingsValidationMessage(id: $0, textKey: validationMessage($0))
    }
    if ProfileRevision.next(after: root.savedProfile?.revision) == nil {
      messages.removeAll { $0.id == .invalidRevision }
      messages.append(.init(id: .invalidRevision, textKey: "Settings have reached the save limit"))
    }
    return messages
  }

  public static func web(_ root: RootState, _ exhibition: ExhibitionState) -> WebSurfaceProps {
    WebSurfaceProps(
      generation: exhibition.generation,
      acceptsInput: root.mode == .exhibiting && exhibition.inputAvailable,
      phase: exhibition.phase, pageLoad: exhibition.pageLoad)
  }

  public static func unlock(
    _ root: RootState, _ administration: AdministrationState, now: Double
  ) -> UnlockProps {
    let biometricLabelKey: String?
    if root.biometricStatus?.enabled == true {
      switch root.biometricStatus?.availability {
      case .available(.faceID): biometricLabelKey = "Unlock with Face ID"
      case .available(.touchID): biometricLabelKey = "Unlock with Touch ID"
      default: biometricLabelKey = nil
      }
    } else {
      biometricLabelKey = nil
    }
    return UnlockProps(
      passcode: administration.passcode,
      failedAttempts: administration.failedAttempts,
      verifying: administration.verification != nil,
      cooldownRemaining: max(0, (administration.cooldownUntil ?? now) - now),
      biometricLabelKey: biometricLabelKey,
      biometricVerifying: root.biometricUnlockOperation != nil,
      biometricFailed: root.biometricUnlockFailed)
  }
}
