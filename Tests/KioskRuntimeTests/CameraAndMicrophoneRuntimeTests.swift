import KioskCore
import KioskRuntime
import Testing

@MainActor
struct CameraAndMicrophoneRuntimeTests {
  @Test func savedSettingShowsTheMacOSAnswerOnTheAdministratorScreen() throws {
    let fixture = RuntimeFixture()
    defer { fixture.runtime.stop() }
    let runtime = fixture.runtime
    runtime.send(
      .bootstrapped(profile: nil, credentialsConfigured: false, displayCount: 1), from: .root)
    runtime.send(.draftChanged(ProfileDraft(profile: try fixture.profile())), from: .settings)
    runtime.send(.draftEdited(.allowsCameraAndMicrophone(true)), from: .settings)
    #expect(runtime.settingsProps.props.cameraAndMicrophoneStatus == nil)
    runtime.send(.saveDraftRequested, from: .settings)
    let save = try #require(fixture.port.effects.last)
    guard case .saveProfile(let profile) = save.kind else {
      Issue.record("Expected profile save")
      return
    }
    fixture.port.deliver(.profileSaved(save.token, profile), source: .profileRepository)
    let request = try #require(fixture.port.effects.last)
    #expect(request.kind == .requestMediaCaptureAccess)
    #expect(runtime.settingsProps.props.cameraAndMicrophoneStatus == .waiting)
    fixture.port.deliver(.mediaCaptureAccessResolved(request.token, .denied), source: .platform)
    #expect(runtime.settingsProps.props.cameraAndMicrophoneStatus == .denied)
  }

  @Test func refusedCameraRequestIsRecordedAsNavigationDiagnostic() throws {
    let fixture = RuntimeFixture()
    defer { fixture.runtime.stop() }
    try fixture.startExhibiting()
    let event = Event.mediaCaptureRequested(
      .init(
        origin: "https://example.com", frameOrigin: "https://example.com", systemAuthorized: true),
      generation: fixture.runtime.snapshot.exhibition.generation)
    let report = fixture.runtime.send(event, from: .webSurface)
    let record = DiagnosticRecord(event: event, report: report, snapshot: fixture.runtime.snapshot)
    #expect(record?.kind == .navigation)
    #expect(record?.rejection == .invalidState)
  }
}
