import Foundation
import KioskCore
import KioskPresentation
import Testing

struct PresentersTests {
  @Test func biometricUnlockButtonMatchesAvailableEnabledSensor() {
    var root = RootState()
    root.mode = .unlocking
    let administration = AdministrationState()
    #expect(Presenters.unlock(root, administration, now: 0).biometricLabelKey == nil)
    root.biometricStatus = .init(availability: .available(.faceID), enabled: true)
    #expect(
      Presenters.unlock(root, administration, now: 0).biometricLabelKey
        == "Unlock with Face ID")
    root.biometricStatus = .init(availability: .unavailable(.lockedOut), enabled: true)
    #expect(Presenters.unlock(root, administration, now: 0).biometricLabelKey == nil)
    root.biometricStatus = .init(availability: .available(.touchID), enabled: true)
    root.biometricUnlockOperation = .init(owner: .credentials, operationID: 1)
    let verifying = Presenters.unlock(root, administration, now: 0)
    #expect(verifying.biometricLabelKey == "Unlock with Touch ID")
    #expect(verifying.biometricVerifying)
  }

  @Test func automaticAllowlistAddressTracksTheDraftWithoutAddingEditableRules() {
    var administration = AdministrationState()
    administration.draft = ProfileDraft(
      profile: KioskProfile(
        startURL: "https://display.example.com/exhibition", navigation: .init(rules: [])))
    var root = RootState()
    root.mode = .administration
    let first = Presenters.settings(root, administration)
    #expect(first.automaticOrigins.map(\.address) == ["https://display.example.com"])
    #expect(first.draft.rules.isEmpty)
    #expect(first.canSave)
    _ = administration.draft?.apply(.startURL("https://next.example.com:8443/other"))
    #expect(
      Presenters.settings(root, administration).automaticOrigins.map(\.address)
        == ["https://next.example.com:8443"])
    _ = administration.draft?.apply(.navigationMode(.denylist))
    #expect(Presenters.settings(root, administration).automaticOrigins.isEmpty)
  }

  @Test func automaticAllowlistAddressesIncludeSequenceEntriesAndTrackEdits() {
    let first = ExhibitionItem(
      kind: .web, content: "https://first.example/home", advance: .after(seconds: 5))
    let second = ExhibitionItem(
      kind: .web, content: "https://second.example/home", advance: .after(seconds: 5))
    var administration = AdministrationState()
    administration.draft = ProfileDraft(
      profile: KioskProfile(
        items: [
          first, second,
          ExhibitionItem(kind: .image, content: "https://first.example/photo.jpg"),
          ExhibitionItem(kind: .video, content: "https://media.example:8443/movie.mp4"),
          ExhibitionItem(kind: .hls, content: "http://disabled.example/live.m3u8"),
          ExhibitionItem(kind: .html, content: "<p>https://ignored.example</p>"),
          ExhibitionItem(kind: .web, content: "https://"),
        ], navigation: .init(rules: [])))
    let expected = [
      "https://first.example", "https://second.example", "https://media.example:8443",
    ]
    let root = RootState()
    #expect(Presenters.settings(root, administration).automaticOrigins.map(\.address) == expected)
    #expect(
      Presenters.settings(root, administration).automaticOrigins.map(\.itemNumbers) == [
        [1, 3], [2], [4],
      ])
    #expect(
      Presenters.webAdministration(root, administration).automaticOrigins.map(\.address) == expected
    )
    _ = administration.draft?.apply(.itemContent(first.id, "https://updated.example/home"))
    _ = administration.draft?.apply(.removeItem(second.id))
    #expect(
      Presenters.settings(root, administration).automaticOrigins.map(\.address) == [
        "https://updated.example", "https://first.example", "https://media.example:8443",
      ])
    #expect(administration.draft?.rules.isEmpty == true)
    _ = administration.draft?.apply(.navigationMode(.denylist))
    #expect(
      Presenters.webAdministration(root, administration).automaticOrigins.isEmpty)
  }

  @Test(arguments: [AppMode.safeHold, .administration, .exhibiting, .unlocking], [false, true])
  func pointerSetupHelpIsLimitedToTheRelevantStoppedExhibition(
    mode: AppMode, failed: Bool
  ) {
    var root = RootState()
    root.mode = mode
    root.pointerCaptureFailed = failed
    #expect(Presenters.root(root).showsPointerSetupHelp == (mode == .safeHold && failed))
  }

  @Test(arguments: [AppMode.exhibiting, .safeHold, .administration])
  func sharedURLFailureWithoutRequestWaitsForAdministration(mode: AppMode) throws {
    var root = RootState()
    root.mode = mode
    root.sharedURL.failure = .expired
    #expect(
      Presenters.sharedURLIntake(root, AdministrationState(), now: 0).presented
        == (mode == .administration))
    root.sharedURL.failure = nil
    root.sharedURL.request = try SharedURLRequest(
      urls: ["https://example.com/shared"], at: Date(timeIntervalSince1970: 0))
    #expect(Presenters.sharedURLIntake(root, AdministrationState(), now: 0).presented)
  }

  @Test(arguments: [false, true], [false, true])
  func windowPreparationIsHiddenForConnectedExternalOutput(
    externalAvailable: Bool, displayOnly: Bool
  ) {
    var root = RootState()
    root.mode = .administration
    root.mobileDisplays = .init(
      deviceAvailable: true, externalAvailable: externalAvailable,
      supportsExhibitionWindow: true, externalDisplayOnly: displayOnly)
    let props = Presenters.settings(root, AdministrationState())
    let expected = !externalAvailable && !displayOnly
    #expect(props.showsExhibitionWindowPreparation == expected)
    #expect(props.canPrepareExternalScene == expected)
  }

  @Test func incompleteDraftIsPreservedAndCannotBeSaved() throws {
    let origin = try #require(Origin(urlString: "https://example.com"))
    let profile = KioskProfile(
      startURL: "https://example.com", navigation: .init(rules: [.init(id: 1, origin: origin)]))
    var root = RootState()
    root.mode = .administration
    root.credentialsConfigured = true
    root.savedProfile = profile
    var administration = AdministrationState()
    administration.savedProfile = profile
    administration.draft = ProfileDraft(profile: profile)
    let saved = Presenters.settings(root, administration)
    #expect(saved.canStart)
    #expect(saved.canSave == false)
    administration.draft?.idleTimeoutText = ""
    let incomplete = Presenters.settings(root, administration)
    #expect(incomplete.idleTimeout == "")
    #expect(incomplete.canStart == false)
    #expect(incomplete.canSave == false)
  }

  @Test func catalogEntryCannotOpenWhileSettingsHaveUnsavedChanges() throws {
    let profile = KioskProfile(
      startURL: "https://example.com", navigation: .init(rules: []))
    var root = RootState()
    root.mode = .administration
    root.catalogLoaded = true
    root.savedProfile = profile
    var administration = AdministrationState()
    administration.savedProfile = profile
    administration.draft = ProfileDraft(profile: profile)
    #expect(Presenters.settings(root, administration).catalog.canSelect)

    administration.draft?.idleTimeoutText = "180"
    #expect(!Presenters.settings(root, administration).catalog.canSelect)
  }

  @Test func invalidFirstRunDraftAlsoBlocksCatalogSelection() {
    var root = RootState()
    root.mode = .administration
    root.catalogLoaded = true
    var administration = AdministrationState()
    administration.draft = ProfileDraft(
      profile: KioskProfile(startURL: "", navigation: .init(rules: [])))
    #expect(!administration.hasUnsavedDraft)

    administration.draft?.idleTimeoutText = "invalid"
    #expect(administration.hasUnsavedDraft)
    #expect(!Presenters.settings(root, administration).catalog.canSelect)
  }

  @Test func unlockingStopsWebInputWithoutChangingSurfaceIdentity() {
    var root = RootState()
    root.mode = .unlocking
    var exhibition = ExhibitionState()
    exhibition.phase = .ready
    exhibition.generation = 3
    let value = Presenters.web(root, exhibition)
    #expect(value.acceptsInput == false)
    #expect(value.generation == 3)
    #expect(Presenters.root(root).showsUnlock)
  }

  @Test func biometricSettingProjectsAvailabilityAndExhibitionGuard() throws {
    var root = RootState()
    root.mode = .administration
    root.credentialsConfigured = true
    let origin = try #require(Origin(urlString: "https://example.com"))
    root.savedProfile = KioskProfile(
      startURL: "https://example.com", navigation: .init(rules: [.init(id: 1, origin: origin)]))
    root.biometricStatus = .init(availability: .unavailable(.notEnrolled), enabled: false)
    let unavailable = Presenters.settings(root, AdministrationState())
    #expect(
      unavailable.biometricUnavailableKey == "Set up Face ID or Touch ID on this device first")
    #expect(!unavailable.canChangeBiometric)
    root.biometricStatus = .init(availability: .available(.faceID), enabled: false)
    let available = Presenters.settings(root, AdministrationState())
    #expect(available.biometricLabelKey == "Unlock with Face ID")
    #expect(available.canChangeBiometric)
    root.biometricOperation = .init(owner: .credentials, operationID: 7)
    let changing = Presenters.settings(root, AdministrationState())
    #expect(changing.biometricChanging)
    #expect(!changing.canStart)
    #expect(!changing.canChangeBiometric)
  }

  @Test func remoteReviewListsMacDeviceSettingChanges() {
    let base = KioskProfile(startURL: "https://example.com", navigation: .init(rules: []))
    var root = RootState()
    var editing = RemoteEditingState(targetID: UUID(), baseProfile: base)
    _ = editing.draft.apply(.allowsCameraAndMicrophone(true))
    _ = editing.draft.apply(.returnsToFront(false))
    root.remote.editing = editing
    let differences = Presenters.remoteManagement(root).reviewDifferences
    #expect(
      differences.map(\.labelKey) == [
        "Allow camera and microphone",
        "Return to the exhibition when another app comes to the front",
      ])
    #expect(differences.map(\.selected) == [.localized("On"), .localized("Off")])
  }
}
