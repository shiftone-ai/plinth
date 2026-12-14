import Foundation
import KioskCore
import Testing

struct CameraAndMicrophoneAccessTests {
  private static let display = DisplayDescriptor(id: "display-1", name: "Main", builtIn: true)

  @Test(arguments: [
    (AppMode.administration, true, true, true),
    (.administration, false, true, false),
    (.administration, true, false, false),
    (.exhibiting, true, true, false),
  ])
  func savingAsksMacOSOnlyFromTheMacAdministratorScreen(
    mode: AppMode, settingOn: Bool, mac: Bool, asks: Bool
  ) throws {
    var profile = try fixtureProfile()
    profile.allowsCameraAndMicrophone = settingOn
    var state = try administration(mac: mac)
    state.mode = mode
    let saved = try save(profile, in: state)
    #expect(saved.effects.contains { $0.kind == .requestMediaCaptureAccess } == asks)
  }

  @Test func theExhibitionStartsOnlyAfterMacOSAnswers() throws {
    var profile = try fixtureProfile()
    profile.allowsCameraAndMicrophone = true
    let saved = try save(profile, in: try administration(mac: true))
    let request = try #require(saved.effects.first { $0.kind == .requestMediaCaptureAccess })
    let early = try step(saved.state, .startExhibitionRequested, source: .settings, id: 3)
    #expect(early.reply != .accepted)
    let answered = try step(
      saved.state, .mediaCaptureAccessResolved(request.token, .denied), source: .platform, id: 4)
    #expect(answered.state.mediaCaptureAccess == .denied)
    let start = try step(answered.state, .startExhibitionRequested, source: .settings, id: 5)
    #expect(start.reply == .accepted)
  }

  @Test func returningToAdministrationAsksAgainWhileTheSettingIsOn() throws {
    var state = try administration(mac: true)
    state.savedProfile?.allowsCameraAndMicrophone = true
    state.mode = .leavingKiosk
    state.administratorSession = true
    let release = OperationToken(owner: .root, operationID: 9)
    state.presentationOperation = release
    state.presentationAcquired = true
    let back = try step(state, .presentationReleased(release), source: .platform, id: 10)
    #expect(back.state.mode == .administration)
    #expect(back.effects.contains { $0.kind == .requestMediaCaptureAccess })
  }

  @Test func loginItemChangesOnlyWhenTheSavedMacPreferenceChanges() throws {
    var profile = try fixtureProfile()
    profile.launchesAtLogin = true
    let enabled = try save(profile, in: administration(mac: true))
    let request = try #require(enabled.effects.first { $0.kind == .loginItem(.setEnabled(true)) })
    let resolved = try step(
      enabled.state, .loginItemResolved(request.token, .requiresApproval), source: .platform, id: 3)
    #expect(resolved.state.loginItemStatus == .requiresApproval)
    let unchanged = try save(profile, in: resolved.state)
    #expect(unchanged.effects.isEmpty)
    profile.launchesAtLogin = false
    let disabled = try save(profile, in: unchanged.state)
    #expect(disabled.effects.contains { $0.kind == .loginItem(.setEnabled(false)) })
    let mobile = try save(try #require(enabled.state.savedProfile), in: administration(mac: false))
    #expect(mobile.effects.isEmpty)
  }

  @Test(arguments: [
    ProfileDraftEdit.allowsCameraAndMicrophone(true), .returnsToFront(false),
    .launchesAtLogin(true),
  ])
  func webAndOtherDeviceEditingOfferMacDeviceSettingsOnlyForMacs(edit: ProfileDraftEdit) throws {
    var administration = AdministrationState()
    administration.draft = ProfileDraft(profile: try fixtureProfile())
    for (options, permitted) in [
      (WebOutputOptions(macDisplays: [Self.display]), true),
      (
        WebOutputOptions(mobileDisplays: .init(deviceAvailable: true, externalAvailable: false)),
        false
      ),
    ] {
      let reply = handled(
        AdministrationMediator.reduce(
          administration, envelope(.draftEdited(edit), source: .webAdministration),
          mode: .exhibiting, webOutputOptions: options))?.reply
      #expect((reply == .accepted) == permitted)
    }
    let target = UUID()
    var state = try self.administration(mac: true)
    state.administratorSession = true
    state.remote.selectedDeviceID = target
    state.remote.editing = .init(targetID: target, baseProfile: try fixtureProfile())
    for (snapshot, permitted) in [
      (
        RemoteStatusSnapshot(
          reportedAt: 0, mode: .exhibiting, savedProfile: nil, activeRevision: nil,
          macDisplays: [Self.display]), true
      ),
      (
        RemoteStatusSnapshot(
          reportedAt: 0, mode: .exhibiting, savedProfile: nil, activeRevision: nil,
          mobileDisplays: .init(deviceAvailable: true, externalAvailable: false)), false
      ),
    ] {
      state.remote.selectedSnapshot = snapshot
      let reply = try step(state, .remoteEditDraftChanged(edit), source: .settings, id: 11).reply
      #expect((reply == .accepted) == permitted)
    }
  }

  private func administration(mac: Bool) throws -> RootState {
    var state = RootState()
    state.mode = .administration
    state.credentialsConfigured = true
    state.savedProfile = try fixtureProfile()
    if mac {
      state.macDisplays = [Self.display]
    } else {
      state.mobileDisplays = .init(deviceAvailable: true, externalAvailable: false)
    }
    return state
  }

  private func save(_ profile: KioskProfile, in state: RootState) throws -> Transition<RootState> {
    var state = state
    let token = OperationToken(owner: .root, operationID: 1)
    state.saveOperation = token
    state.pendingProfile = profile
    return try step(state, .profileSaved(token, profile), source: .profileRepository, id: 2)
  }

  private func step(_ state: RootState, _ event: Event, source: NodeID, id: UInt64) throws
    -> Transition<RootState>
  {
    try #require(handled(RootMediator.reduce(state, envelope(event, source: source, id: id))))
  }
}
