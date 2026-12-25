import AppKit
import Foundation
import KioskCore
import KioskRuntime
import Testing

@MainActor
struct MediaPreloadTests {
  @Test(.timeLimit(.minutes(1)), arguments: [ExhibitionItem.Kind.image, .video])
  @available(macOS 15.0, *)
  func aPreloadedItemIsNotDownloadedAgainOnItsTurn(_ kind: ExhibitionItem.Kind) async throws {
    let fixture = try await Fixture()
    defer { fixture.stop() }
    let item = try fixture.item(kind)
    let adapter = fixture.adapter()
    await adapter.preload(item, token: token(1))
    #expect(adapter.player == nil)
    let event = try await firstEvent(adapter, item, token(2))
    #expect(event == .itemReady(token(2)))
    #expect(fixture.server.requestPaths.count == 1)
  }

  @Test(.timeLimit(.minutes(1)))
  @available(macOS 15.0, *)
  func aPreloadStillRunningOnItsTurnContinuesAsTheSameDownload() async throws {
    let fixture = try await Fixture()
    defer { fixture.stop() }
    fixture.server.resources["/current"] = ("image/png", try Fixture.image())
    let current = ExhibitionItem(kind: .image, content: fixture.server.origin + "/current")
    let item = try fixture.item(.image)
    let host = SurfaceHost()
    let adapter = fixture.adapter(host: host)
    #expect(try await firstEvent(adapter, current, token(3)) == .itemReady(token(3)))
    fixture.server.heldPath = "/media"
    async let preload: Void = adapter.preload(item, token: token(1))
    await fixture.server.waitForHeldRequest()
    async let shown = firstEvent(adapter, item, token(2))
    var removals = host.removals.makeAsyncIterator()
    try #require(await removals.next(isolation: MainActor.shared) != nil)
    fixture.server.releaseHeldRequest()
    #expect(try await shown == .itemReady(token(2)))
    await preload
    #expect(fixture.server.requestPaths.filter { $0 == "/media" }.count == 1)
  }

  @Test(.timeLimit(.minutes(1)), arguments: [false, true])
  @available(macOS 15.0, *)
  func aFailedPreloadLeavesTheItemOnDisplayAndLoadsAgainOnItsTurn(_ storageIsFull: Bool)
    async throws
  {
    let fixture = try await Fixture()
    defer { fixture.stop() }
    fixture.server.resources["/current"] = ("video/mp4", try Fixture.video())
    let current = ExhibitionItem(kind: .video, content: fixture.server.origin + "/current")
    let next = try fixture.item(.image)
    let adapter = fixture.adapter(availableCapacity: storageIsFull ? 0 : nil)
    #expect(try await firstEvent(adapter, current, token(1)) == .itemReady(token(1)))
    let player = try #require(adapter.player)
    if !storageIsFull { fixture.server.resources["/media"] = ("image/png", Data("broken".utf8)) }
    await adapter.preload(next, token: token(2))
    #expect(adapter.player === player)
    fixture.server.resources["/media"] = ("image/png", try Fixture.image())
    #expect(try await firstEvent(adapter, next, token(3)) == .itemReady(token(3)))
    #expect(fixture.server.requestPaths.filter { $0 == "/media" }.count == 2)
  }

  @Test(.timeLimit(.minutes(1)))
  @available(macOS 15.0, *)
  func stoppingBeforePlaybackIsReadyKeepsTheStoredVideo() async throws {
    let fixture = try await Fixture()
    defer { fixture.stop() }
    let item = try fixture.item(.video)
    let adapter = fixture.adapter()
    _ = await adapter.events(for: item, token: token(1))
    try #require(adapter.player?.currentItem?.status == .unknown)
    adapter.releaseSurface()
    #expect(fixture.store().file(for: item.content) != nil)
  }

  @Test(.timeLimit(.minutes(1)))
  @available(macOS 15.0, *)
  func aVideoThatFailsToPlayIsRemovedWhenItsTurnEnds() async throws {
    let fixture = try await Fixture()
    defer { fixture.stop() }
    let item = try fixture.item(.video)
    fixture.server.resources["/media"] = ("video/mp4", Data("broken".utf8))
    let adapter = fixture.adapter()
    let event = try await firstEvent(adapter, item, token(1))
    guard case .webFailed = event else {
      Issue.record("Expected a playback failure, got \(event)")
      return
    }
    try #require(fixture.store().file(for: item.content) != nil)
    adapter.releaseSurface()
    #expect(fixture.store().file(for: item.content) == nil)
  }

  enum Origin: CaseIterable {
    case unchanged, changed, unreachable, withoutValidator, serverError, notFound
  }

  @Test(.timeLimit(.minutes(1)), arguments: Origin.allCases)
  @available(macOS 15.0, *)
  func aStoredVideoIsCheckedOnceForEachExhibition(_ origin: Origin) async throws {
    let fixture = try await Fixture()
    defer { fixture.stop() }
    let item = try fixture.item(.video)
    fixture.server.entityTags["/media"] = origin == .withoutValidator ? nil : "\"one\""
    let first = fixture.adapter()
    first.beginVideoSequence(addresses: [item.content])
    await first.preload(item, token: token(1))
    first.cancelPreload()
    let stored = try #require(fixture.store().file(for: item.content))

    switch origin {
    case .unchanged, .withoutValidator: break
    case .changed: fixture.server.entityTags["/media"] = "\"two\""
    case .unreachable: fixture.server.unreachablePaths = ["/media"]
    case .serverError: fixture.server.failureStatuses["/media"] = "503 Service Unavailable"
    case .notFound: fixture.server.failureStatuses["/media"] = "404 Not Found"
    }
    let restarted = fixture.adapter()
    restarted.beginVideoSequence(addresses: [item.content])
    let shown = try await firstEvent(restarted, item, token(2))
    if origin == .notFound {
      #expect(shown == .webFailed(token(2), .network))
      #expect(fixture.store().file(for: item.content) == stored)
      return
    }
    #expect(shown == .itemReady(token(2)))
    let requests = fixture.server.requestPaths.count
    #expect(requests > 1)
    #expect(try await firstEvent(restarted, item, token(3)) == .itemReady(token(3)))
    #expect(fixture.server.requestPaths.count == requests)
    let kept = try #require(fixture.store().file(for: item.content))
    #expect((kept == stored) == [.unchanged, .unreachable, .serverError].contains(origin))
  }

  @available(macOS 15.0, *)
  private func firstEvent(
    _ adapter: NativeMediaAdapter, _ item: ExhibitionItem, _ token: OperationToken
  ) async throws -> Event {
    var events = await adapter.events(for: item, token: token).makeAsyncIterator()
    return try #require(await events.next(isolation: MainActor.shared))
  }

  private func token(_ id: UInt64) -> OperationToken {
    OperationToken(owner: .exhibition, operationID: id, webGeneration: 1)
  }
}

/// Reports when the surface of the item on display is released for the next turn.
@MainActor
private final class SurfaceHost: NSView {
  let removals: AsyncStream<Void>
  private let removal: AsyncStream<Void>.Continuation

  init() {
    (removals, removal) = AsyncStream.makeStream()
    super.init(frame: .zero)
  }

  required init?(coder: NSCoder) { nil }

  override func willRemoveSubview(_ subview: NSView) {
    super.willRemoveSubview(subview)
    removal.yield()
  }
}

@MainActor
private final class Fixture {
  let server: FixtureServer
  private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
    "plinth-media-preload-\(UUID())")
  private var adapters: [NativeMediaAdapter] = []

  init() async throws {
    server = try FixtureServer()
    try await server.start()
  }

  func item(_ kind: ExhibitionItem.Kind) throws -> ExhibitionItem {
    server.resources["/media"] =
      kind == .image ? ("image/png", try Self.image()) : ("video/mp4", try Self.video())
    return ExhibitionItem(kind: kind, content: server.origin + "/media")
  }

  func store(availableCapacity: Int64? = nil) -> DownloadedVideoStore {
    DownloadedVideoStore(directory: directory, availableCapacity: { availableCapacity })
  }

  func adapter(availableCapacity: Int64? = nil, host: NSView = NSView()) -> NativeMediaAdapter {
    let adapter = NativeMediaAdapter(
      host: host, videos: store(availableCapacity: availableCapacity))
    adapter.send = { _ in .navigation(.allow) }
    adapters.append(adapter)
    return adapter
  }

  func stop() {
    for adapter in adapters {
      adapter.releaseSurface()
      adapter.cancelPreload()
    }
    server.stop()
    try? FileManager.default.removeItem(at: directory)
  }

  static func image() throws -> Data {
    let bitmap = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 2, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0))
    return try #require(bitmap.representation(using: .png, properties: [:]))
  }

  static func video() throws -> Data {
    try Data(contentsOf: #require(Bundle.module.url(forResource: "video", withExtension: "mp4")))
  }
}
