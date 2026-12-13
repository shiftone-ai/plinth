import KioskCore
import Testing

struct CameraAndMicrophoneTests {
  @Test(arguments: [
    (true, "https://example.com", "https://example.com", true, true),
    (true, "https://start.example", "https://start.example", true, true),
    (false, "https://example.com", "https://example.com", true, false),
    (true, "https://other.example", "https://other.example", true, false),
    (true, "https://example.com", "https://other.example", true, false),
    (true, "https://example.com", "https://example.com", false, false),
  ])
  func pagesReceiveCameraAndMicrophoneOnlyFromAllowedOriginsAfterMacOSAllowsThem(
    settingOn: Bool, origin: String, frameOrigin: String, systemAuthorized: Bool, granted: Bool
  ) throws {
    var profile = try fixtureProfile(startURL: "https://start.example/home")
    profile.allowsCameraAndMicrophone = settingOn
    let state = try readyExhibition(profile: profile)
    let request = MediaCaptureRequest(
      origin: origin, frameOrigin: frameOrigin, systemAuthorized: systemAuthorized)
    let result = try #require(
      handled(
        ExhibitionMediator.reduce(
          state,
          envelope(
            .mediaCaptureRequested(request, generation: state.generation), source: .webSurface))))
    #expect((result.reply == .accepted) == granted)
    #expect(result.state == state)
    #expect(result.effects.isEmpty)
  }

  @Test(arguments: [
    (NavigationPolicy.Mode.denylist, "https://start.example", "https://start.example/home", true),
    (.denylist, "https://elsewhere.example", "https://start.example/home", false),
    (.allowlist, "http://start.example", "http://start.example/home", false),
    (.denylist, "http://start.example", "http://start.example/home", false),
  ])
  func onlyTheItemsOwnOrAnAllowedHTTPSOriginReceivesCameraAndMicrophone(
    mode: NavigationPolicy.Mode, origin: String, startURL: String, granted: Bool
  ) throws {
    var profile = try fixtureProfile(startURL: startURL)
    profile.navigation = NavigationPolicy(
      mode: mode, rules: profile.navigation.rules, allowsHTTP: true)
    profile.allowsCameraAndMicrophone = true
    let state = try readyExhibition(profile: profile)
    let request = MediaCaptureRequest(origin: origin, frameOrigin: origin, systemAuthorized: true)
    let result = handled(
      ExhibitionMediator.reduce(
        state,
        envelope(.mediaCaptureRequested(request, generation: state.generation), source: .webSurface)
      ))
    #expect((result?.reply == .accepted) == granted)
  }

  @Test func htmlDocumentsAndReplacedPagesNeverReceiveCameraOrMicrophone() throws {
    var profile = try fixtureProfile()
    profile.allowsCameraAndMicrophone = true
    let request = MediaCaptureRequest(
      origin: "https://example.com", frameOrigin: "https://example.com", systemAuthorized: true)
    let web = try readyExhibition(profile: profile)
    let replaced = handled(
      ExhibitionMediator.reduce(
        web,
        envelope(
          .mediaCaptureRequested(request, generation: web.generation + 1), source: .webSurface)))
    #expect(replaced?.reply != .accepted)
    profile.items = [ExhibitionItem(kind: .html, content: "<p>Camera</p>")]
    let html = try readyExhibition(profile: profile)
    let document = handled(
      ExhibitionMediator.reduce(
        html,
        envelope(.mediaCaptureRequested(request, generation: html.generation), source: .webSurface)
      ))
    #expect(document?.reply != .accepted)
  }
}
