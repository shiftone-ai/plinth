import AVFoundation
import AppKit
import Foundation
import KioskCore
import KioskMacApp
import KioskRuntime
import Testing
import WebKit

@Suite(.enabled(if: ProcessInfo.processInfo.environment["PLINTH_NATIVE_TESTS"] == "1"), .serialized)
@MainActor
struct NativeMediaSequenceTests {
  @Test(.timeLimit(.minutes(1)), arguments: ["/binary", "/deny-redirect", "/video.mp4"])
  @available(macOS 15.0, *)
  func invalidMediaAndDeniedRedirectNeverBecomeReady(_ path: String) async throws {
    let server = try FixtureServer()
    try await server.start()
    defer { server.stop() }
    let videos = FileManager.default.temporaryDirectory.appendingPathComponent(
      "plinth-native-media-\(UUID())")
    let adapter = NativeMediaAdapter(
      host: NSView(), videos: DownloadedVideoStore(directory: videos))
    defer {
      adapter.releaseSurface()
      try? FileManager.default.removeItem(at: videos)
    }
    var requested: [String] = []
    adapter.send = { event in
      guard case .mediaReferenceRequested(let address, _) = event else { return nil }
      requested.append(address)
      return .navigation(address.contains("localhost") ? .cancel(.urlBlocked) : .allow)
    }
    let token = OperationToken(owner: .exhibition, ownerEpoch: 1, operationID: 1, webGeneration: 1)
    let stream = await adapter.events(
      for: .init(kind: path == "/video.mp4" ? .hls : .image, content: server.origin + path),
      token: token)
    var events = stream.makeAsyncIterator()
    let event = try #require(await events.next(isolation: MainActor.shared))
    #expect(event == .webFailed(token, path == "/deny-redirect" ? .policyDenied : .decoding))
    #expect(adapter.player == nil)
    #expect(server.requestPaths == [path])
    if path == "/deny-redirect" { #expect(requested.contains(server.blockedURL)) }
  }

  @Test(.timeLimit(.minutes(1)), arguments: [ExhibitionItem.Kind.video, .hls])
  @available(macOS 15.0, *)
  func realHTTPImageAndMutedVideoAdvanceToHTMLAndStopTheOldPlayer(_ kind: ExhibitionItem.Kind)
    async throws
  {
    _ = NSApplication.shared
    let originalPresentation = NSApplication.shared.presentationOptions
    let server = try FixtureServer()
    try await server.start()
    defer { server.stop() }
    let hls = try #require(Bundle.module.url(forResource: "hls", withExtension: nil))
    for file in try FileManager.default.contentsOfDirectory(
      at: hls, includingPropertiesForKeys: nil)
    {
      server.resources["/hls/" + file.lastPathComponent] = (
        file.pathExtension == "m3u8" ? "application/vnd.apple.mpegurl" : "video/mp2t",
        try Data(contentsOf: file)
      )
    }
    let bitmap = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 2, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0))
    for x in 0..<4 {
      for y in 0..<2 {
        bitmap.setColor(NSColor(deviceRed: 0.8, green: 0.1, blue: 0.1, alpha: 1), atX: x, y: y)
      }
    }
    server.resources["/picture.png"] = (
      "image/png", try #require(bitmap.representation(using: .png, properties: [:]))
    )
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
      "plinth-native-media-\(UUID())")
    defer { try? FileManager.default.removeItem(at: directory) }
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 720, height: 480), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let web = WebKitAdapter()
    window.contentView = web.host
    let videos = directory.appendingPathComponent("videos")
    let media = NativeMediaAdapter(
      host: web.host, videos: DownloadedVideoStore(directory: videos))
    let clock = MediaSequenceClock()
    let displays = MediaSequenceDisplay()
    let service = "ai.shiftone.plinth.tests.\(UUID())"
    let port = NativeEffectPort(
      web: web,
      presentation: PresentationAdapter(window: window, preview: true, displays: displays),
      repository: ProfileRepository(fileURL: directory.appendingPathComponent("profile.json")),
      credentials: CredentialStore(service: service, keychain: .testDefaults),
      biometrics: BiometricCredentialAdapter(
        service: service, enableReason: { "Enable" }, unlockReason: { "Unlock" }),
      clock: clock, displays: displays, media: media)
    let executor = EffectExecutor(port: port)
    let runtime = RootRuntime(clock: clock, executor: executor)
    defer { runtime.stop() }
    let stream = AsyncStream<Event>.makeStream()
    defer { stream.continuation.finish() }
    let deliver = executor.resultSink
    executor.resultSink = { event, source in
      deliver?(event, source)
      stream.continuation.yield(event)
    }
    web.send = { [weak runtime] event in
      let reply = runtime?.send(event, from: .webSurface).reply
      stream.continuation.yield(event)
      return reply
    }
    media.send = web.send
    let profile = KioskProfile(
      items: [
        .init(
          kind: .image, content: server.origin + "/picture.png", advance: .after(seconds: 3_600)),
        .init(
          kind: kind, content: server.origin + (kind == .hls ? "/hls/index.m3u8" : "/video.mp4"),
          advance: kind == .hls ? .after(seconds: 3_600) : .videoEnd(maximumDuration: nil)),
        .init(
          kind: .html, content: "<p id='after'>After video</p>", advance: .after(seconds: 3_600)),
      ], navigation: .init(rules: [], allowsHTTP: true))
    var events = stream.stream.makeAsyncIterator()
    runtime.send(
      .bootstrapped(profile: profile, credentialsConfigured: true, displayCount: 1), from: .root)
    try await wait(.ready, events: &events)
    #expect(runtime.snapshot.exhibition.currentItemIndex == 0)
    #expect(runtime.snapshot.root.mode == .exhibiting)
    #expect(server.requestPaths.contains("/picture.png"))
    #expect(web.webView == nil)
    #expect(media.player == nil)
    clock.now = 3_600
    runtime.send(
      .itemDeadlineReached(try #require(runtime.snapshot.exhibition.itemOperation)),
      from: .idleClock)
    try await wait(.ready, events: &events)
    #expect(runtime.snapshot.exhibition.currentItemIndex == 1)
    let player = try #require(media.player)
    #expect(player.isMuted)
    #expect(player.currentItem?.status == .readyToPlay)
    try await observePlayback(player)
    #expect(player.currentItem?.presentationSize.width ?? 0 > 0)
    if kind == .video {
      try await wait(.ended, events: &events)
    } else {
      #expect(server.requestPaths.contains("/hls/segment-00.ts"))
      clock.now = 7_200
      runtime.send(
        .itemDeadlineReached(try #require(runtime.snapshot.exhibition.itemOperation)),
        from: .idleClock)
      if let release = runtime.snapshot.exhibition.releaseOperation {
        await executor.registry.waitForOperation(release)
      }
    }
    #expect(player.rate == 0)
    #expect(player.currentItem == nil)
    try await wait(.web, events: &events)
    let view = try #require(web.webView)
    #expect(
      try await view.evaluateJavaScript("document.getElementById('after').textContent") as? String
        == "After video")
    #expect(media.player == nil)
    #expect(runtime.snapshot.exhibition.currentItemIndex == 2)
    #expect(runtime.snapshot.root.activeProfile == profile)
    #expect(runtime.send(.shortcutResetRequested, from: .platform).reply == .accepted)
    try await wait(.ready, events: &events)
    #expect(runtime.snapshot.exhibition.currentItemIndex == 0)
    clock.now += 3_600
    runtime.send(
      .itemDeadlineReached(try #require(runtime.snapshot.exhibition.itemOperation)),
      from: .idleClock)
    try await wait(.ready, events: &events)
    let restartedPlayer = try #require(media.player)
    try await observePlayback(restartedPlayer)
    if kind == .video {
      #expect(server.requestPaths.filter { $0 == "/video.mp4" }.count == 1)
      #expect(FileManager.default.fileExists(atPath: videos.path))
    }
    #expect(runtime.send(.shortcutResetRequested, from: .platform).reply == .accepted)
    try await wait(.ready, events: &events)
    #expect(restartedPlayer.rate == 0)
    #expect(restartedPlayer.currentItem == nil)
    #expect(media.player == nil)
    #expect(web.webView == nil)
    #expect(runtime.snapshot.exhibition.currentItemIndex == 0)
    runtime.send(.webStopExhibitionRequested, from: .webAdministration)
    if let release = runtime.snapshot.exhibition.releaseOperation {
      await executor.registry.waitForOperation(release)
    }
    if let release = runtime.snapshot.root.presentationOperation {
      await executor.registry.waitForOperation(release)
    }
    #expect(web.webView == nil)
    #expect(media.player == nil)
    #expect(runtime.snapshot.root.mode == .paused)
    if kind == .video {
      let kept = DownloadedVideoStore(directory: videos)
      #expect(kept.file(for: profile.items[1].content) != nil)
    }
    #expect(NSApplication.shared.presentationOptions == originalPresentation)
  }

  @available(macOS 15.0, *)
  private func observePlayback(_ player: AVPlayer) async throws {
    let times = AsyncStream<Double>.makeStream()
    let observer = player.addPeriodicTimeObserver(
      forInterval: CMTime(seconds: 0.05, preferredTimescale: 600), queue: .main
    ) { time in
      times.continuation.yield(time.seconds)
    }
    defer {
      player.removeTimeObserver(observer)
      times.continuation.finish()
    }
    for await seconds in times.stream where seconds > 0.1 { return }
    throw MediaSequenceFailure.playback
  }

  private enum Expected { case ready, ended, web }
  @available(macOS 15.0, *)
  private func wait(_ expected: Expected, events: inout AsyncStream<Event>.Iterator) async throws {
    while let event = await events.next(isolation: MainActor.shared) {
      switch (expected, event) {
      case (.ready, .itemReady), (.ended, .itemEnded), (.web, .webFinished): return
      case (_, .webFailed(_, let failure)):
        Issue.record("Content failed: \(failure)")
        throw MediaSequenceFailure.playback
      default: break
      }
    }
    throw MediaSequenceFailure.playback
  }
}

@MainActor
private final class MediaSequenceClock: ClockPort { var now: Double = 0 }
@MainActor
private final class MediaSequenceDisplay: DisplayReadingPort {
  let count = 1
  let exhibitionFrame: CGRect? = CGRect(x: 0, y: 0, width: 720, height: 480)
}
private enum MediaSequenceFailure: Error { case playback }
