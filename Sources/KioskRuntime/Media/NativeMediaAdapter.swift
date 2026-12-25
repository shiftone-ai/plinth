import AVFoundation
import Foundation
import KioskCore

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

@MainActor
public final class NativeMediaAdapter {
  public var send: (@MainActor (Event) -> Reply?)?
  public private(set) var player: AVPlayer?
  private let canvas = MediaCanvas()
  private let attach: @MainActor (MediaCanvas) -> Void
  private var token: OperationToken?
  private var continuation: AsyncStream<Event>.Continuation?
  private var fetch: MediaFetch?
  private var preloaded: MediaFetch?
  private var statusObservation: NSKeyValueObservation?
  private var notificationObservers: [any NSObjectProtocol] = []
  private let videos: DownloadedVideoStore
  private var playingVideo: String?
  private var playbackFailed = false

  #if os(macOS)
    public init(host: NSView, videos: DownloadedVideoStore) {
      self.videos = videos
      attach = { canvas in
        canvas.frame = host.bounds
        canvas.autoresizingMask = [.width, .height]
        host.addSubview(canvas)
      }
    }
  #else
    public init(host: UIView, videos: DownloadedVideoStore) {
      self.videos = videos
      attach = { canvas in
        canvas.frame = host.bounds
        canvas.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(canvas)
      }
    }
  #endif

  public func beginVideoSequence(addresses: [String]) {
    videos.beginSequence(addresses: addresses)
  }

  /// Retrieves the next item without touching the item on display. A failure only discards it.
  public func preload(_ item: ExhibitionItem, token: OperationToken) async {
    cancelPreload()
    let fetch = makeFetch(item, token: token, isOnDisplay: false)
    preloaded = fetch
    if item.kind == .video { videos.nextAddress = item.content }
    await retrieve(fetch)
    if case .failure = fetch.outcome, preloaded === fetch { cancelPreload() }
  }

  public func events(for item: ExhibitionItem, token: OperationToken) async -> AsyncStream<Event> {
    releaseSurface()
    let stream = AsyncStream<Event>.makeStream()
    self.token = token
    continuation = stream.continuation
    guard [.image, .video, .hls].contains(item.kind) else {
      stream.continuation.yield(.webFailed(token, .policyDenied))
      return stream.stream
    }
    if item.kind == .video { videos.currentAddress = item.content }
    let fetch: MediaFetch
    if let preloaded = takePreload(of: item) {
      fetch = preloaded
      self.fetch = fetch
      await fetch.waitUntilFinished()
    } else {
      fetch = makeFetch(item, token: token, isOnDisplay: true)
      self.fetch = fetch
      await retrieve(fetch)
    }
    guard self.token == token, !Task.isCancelled else { return stream.stream }
    do {
      if let content = try fetch.outcome?.get() {
        show(content, of: item, token: token, continuation: stream.continuation)
      }
    } catch {
      stream.continuation.yield(.webFailed(token, Self.failure(error)))
    }
    return stream.stream
  }

  private func show(
    _ content: MediaContent, of item: ExhibitionItem, token: OperationToken,
    continuation: AsyncStream<Event>.Continuation
  ) {
    attach(canvas)
    switch content {
    case .image(let image):
      canvas.show(image)
      continuation.yield(.itemReady(token))
    case .video(let file):
      playingVideo = item.content
      videos.markUsed(item.content)
      startPlayer(url: file, token: token, continuation: continuation)
    case .stream(let playlist):
      startPlayer(url: playlist, token: token, continuation: continuation)
    }
  }

  private func makeFetch(_ item: ExhibitionItem, token: OperationToken, isOnDisplay: Bool)
    -> MediaFetch
  {
    MediaFetch(
      item: item, token: token, isOnDisplay: isOnDisplay,
      authorize: { [weak self] in self?.authorize($0, token: token) == true },
      hasCapacity: { [videos] in videos.hasCapacity(for: $0) })
  }

  private func takePreload(of item: ExhibitionItem) -> MediaFetch? {
    guard let preloaded, preloaded.item == item else { return nil }
    self.preloaded = nil
    videos.nextAddress = nil
    if case .success(.video) = preloaded.outcome, videos.file(for: item.content) == nil {
      return nil
    }
    preloaded.isOnDisplay = true
    return preloaded
  }

  private func retrieve(_ fetch: MediaFetch) async {
    do { fetch.finish(.success(try await content(for: fetch))) } catch {
      fetch.finish(.failure(error))
    }
  }

  private func content(for fetch: MediaFetch) async throws -> MediaContent {
    let address = fetch.item.content
    guard authorize(address, token: fetch.token), let url = URL(string: address)
    else { throw MediaLoadFailure.policy }
    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
    let stored = fetch.item.kind == .video ? videos.file(for: address) : nil
    if let stored {
      guard videos.needsUpdateCheck(address) else { return .video(stored) }
      let validator = videos.validator(for: address)
      request.setValue(validator?.entityTag, forHTTPHeaderField: "If-None-Match")
      request.setValue(validator?.lastModified, forHTTPHeaderField: "If-Modified-Since")
    }
    do {
      let (temporary, response) = try await fetch.download(request)
      defer { try? FileManager.default.removeItem(at: temporary) }
      guard !fetch.cancelled else { throw CancellationError() }
      guard let finalURL = response.url, authorize(finalURL.absoluteString, token: fetch.token)
      else { throw MediaLoadFailure.policy }
      if let stored, response.statusCode == 304 || (500...599).contains(response.statusCode) {
        videos.finishUpdateCheck(of: address)
        return .video(stored)
      }
      guard (200...299).contains(response.statusCode) else { throw MediaLoadFailure.response }
      return try content(of: fetch.item, in: temporary, response: response, from: finalURL)
    } catch let error as URLError {
      guard let stored, !fetch.cancelled, Self.unreachableCodes.contains(error.code)
      else { throw error }
      videos.finishUpdateCheck(of: address)
      return .video(stored)
    }
  }

  private func content(
    of item: ExhibitionItem, in file: URL, response: HTTPURLResponse, from address: URL
  ) throws -> MediaContent {
    switch item.kind {
    case .image:
      guard let image = MediaImage(data: try Data(contentsOf: file)), image.isDisplayable
      else { throw MediaLoadFailure.decoding }
      return .image(image)
    case .video:
      let validator = DownloadedVideoStore.Validator(
        entityTag: response.value(forHTTPHeaderField: "ETag"),
        lastModified: response.value(forHTTPHeaderField: "Last-Modified"))
      return .video(try videos.store(file, for: item.content, validator: validator))
    case .hls, .web, .html:
      let header = try Data(contentsOf: file, options: .mappedIfSafe).prefix(9)
      guard
        header.starts(with: Data("#EXTM3U\n".utf8))
          || header.starts(with: Data("#EXTM3U\r\n".utf8))
      else { throw MediaLoadFailure.decoding }
      // The playlist entry point has been checked. HLS's embedded resources are not
      // isolated by the main-reference origin policy, as with embedded Web resources.
      return .stream(address)
    }
  }

  private static let unreachableCodes: Set<URLError.Code> = [
    .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
    .dnsLookupFailed, .timedOut, .internationalRoamingOff, .dataNotAllowed, .callIsActive,
  ]

  private func authorize(_ address: String, token: OperationToken) -> Bool {
    send?(.mediaReferenceRequested(url: address, token)) == .navigation(.allow)
  }

  private func startPlayer(
    url: URL, token: OperationToken, continuation: AsyncStream<Event>.Continuation
  ) {
    let item = AVPlayerItem(url: url)
    let player = AVPlayer(playerItem: item)
    player.isMuted = true
    player.actionAtItemEnd = .pause
    self.player = player
    canvas.playerLayer.player = player
    statusObservation = item.observe(\.status, options: [.initial, .new]) { item, _ in
      switch item.status {
      case .readyToPlay: continuation.yield(.itemReady(token))
      case .failed: continuation.yield(.webFailed(token, item.error.map(Self.failure) ?? .decoding))
      default: break
      }
    }
    notificationObservers = [
      NotificationCenter.default.addObserver(
        forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: nil
      ) { _ in continuation.yield(.itemEnded(token)) },
      NotificationCenter.default.addObserver(
        forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated {
          if self?.token == token { self?.playbackFailed = true }
        }
        continuation.yield(.webFailed(token, .decoding))
      },
    ]
    player.play()
  }

  private nonisolated static func failure(_ error: any Error) -> WebFailure {
    if case MediaLoadFailure.policy = error { return .policyDenied }
    if case MediaLoadFailure.decoding = error { return .decoding }
    let native = error as NSError
    if native.domain == NSURLErrorDomain,
      [
        NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateHasBadDate,
        NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasUnknownRoot,
        NSURLErrorServerCertificateNotYetValid,
      ].contains(native.code)
    {
      return .tls
    }
    return .network
  }

  public func cancel(_ token: OperationToken) {
    if self.token == token { releaseSurface() }
    if preloaded?.token == token { cancelPreload() }
  }

  public func cancelPreload() {
    preloaded?.cancel()
    preloaded = nil
    videos.nextAddress = nil
  }

  public func releaseSurface() {
    let unplayable = player?.currentItem?.status == .failed || playbackFailed
    token = nil
    fetch?.cancel()
    fetch = nil
    statusObservation?.invalidate()
    statusObservation = nil
    for observer in notificationObservers { NotificationCenter.default.removeObserver(observer) }
    notificationObservers = []
    player?.pause()
    player?.replaceCurrentItem(with: nil)
    player = nil
    canvas.clear()
    canvas.removeFromSuperview()
    if let playingVideo, unplayable { videos.remove(playingVideo) }
    playingVideo = nil
    videos.currentAddress = nil
    playbackFailed = false
    continuation?.finish()
    continuation = nil
  }
}

extension MediaImage {
  fileprivate var isDisplayable: Bool {
    #if os(macOS)
      isValid
    #else
      true
    #endif
  }
}

#if os(macOS)
  @MainActor
  private final class MediaCanvas: NSView {
    let playerLayer = AVPlayerLayer()
    private let imageView = NSImageView()
    override init(frame: NSRect) {
      super.init(frame: frame)
      wantsLayer = true
      layer?.backgroundColor = NSColor.black.cgColor
      layer?.addSublayer(playerLayer)
      playerLayer.videoGravity = .resizeAspect
      imageView.imageScaling = .scaleProportionallyUpOrDown
      imageView.autoresizingMask = [.width, .height]
      addSubview(imageView)
    }
    required init?(coder: NSCoder) { nil }
    override func layout() {
      super.layout()
      imageView.frame = bounds
      playerLayer.frame = bounds
    }
    func show(_ image: MediaImage) { imageView.image = image }
    func clear() {
      imageView.image = nil
      playerLayer.player = nil
    }
  }
#else
  @MainActor
  private final class MediaCanvas: UIView {
    let playerLayer = AVPlayerLayer()
    private let imageView = UIImageView()
    override init(frame: CGRect) {
      super.init(frame: frame)
      backgroundColor = .black
      layer.addSublayer(playerLayer)
      playerLayer.videoGravity = .resizeAspect
      imageView.contentMode = .scaleAspectFit
      imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      addSubview(imageView)
    }
    required init?(coder: NSCoder) { nil }
    override func layoutSubviews() {
      super.layoutSubviews()
      imageView.frame = bounds
      playerLayer.frame = bounds
    }
    func show(_ image: MediaImage) { imageView.image = image }
    func clear() {
      imageView.image = nil
      playerLayer.player = nil
    }
  }
#endif
