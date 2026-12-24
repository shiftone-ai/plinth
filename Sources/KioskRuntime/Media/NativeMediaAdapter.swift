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
  private var session: URLSession?
  private var statusObservation: NSKeyValueObservation?
  private var notificationObservers: [any NSObjectProtocol] = []
  private let videos: DownloadedVideoStore
  private var playingVideo: String?
  private var playbackFailed = false

  #if os(macOS)
    public init(host: NSView, videos: DownloadedVideoStore = DownloadedVideoStore()) {
      self.videos = videos
      attach = { canvas in
        canvas.frame = host.bounds
        canvas.autoresizingMask = [.width, .height]
        host.addSubview(canvas)
      }
    }
  #else
    public init(host: UIView, videos: DownloadedVideoStore = DownloadedVideoStore()) {
      self.videos = videos
      attach = { canvas in
        canvas.frame = host.bounds
        canvas.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(canvas)
      }
    }
  #endif

  public func events(for item: ExhibitionItem, token: OperationToken) async -> AsyncStream<Event> {
    releaseSurface()
    let stream = AsyncStream<Event>.makeStream()
    self.token = token
    continuation = stream.continuation
    guard authorize(item.content, token: token), let url = URL(string: item.content),
      [.image, .video, .hls].contains(item.kind)
    else {
      stream.continuation.yield(.webFailed(token, .policyDenied))
      return stream.stream
    }
    if item.kind == .video, let file = videos.file(for: item.content) {
      attach(canvas)
      playingVideo = item.content
      startPlayer(url: file, token: token, continuation: stream.continuation)
      return stream.stream
    }
    let delegate = MediaRedirectDelegate { [weak self] address in
      self?.authorize(address, token: token) == true
    }
    let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
    self.session = session
    do {
      let (temporary, response) = try await session.download(for: URLRequest(url: url))
      defer { try? FileManager.default.removeItem(at: temporary) }
      guard self.token == token, !Task.isCancelled else { return stream.stream }
      guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
        let finalURL = response.url
      else { throw MediaLoadFailure.response }
      guard authorize(finalURL.absoluteString, token: token) else { throw MediaLoadFailure.policy }
      attach(canvas)
      if item.kind == .image {
        let data = try Data(contentsOf: temporary)
        guard canvas.showImage(data) else { throw MediaLoadFailure.decoding }
        stream.continuation.yield(.itemReady(token))
      } else {
        let playbackURL: URL
        if item.kind == .video {
          playbackURL = try videos.store(temporary, for: item.content)
          playingVideo = item.content
        } else {
          let header = try Data(contentsOf: temporary, options: .mappedIfSafe).prefix(9)
          guard
            header.starts(with: Data("#EXTM3U\n".utf8))
              || header.starts(with: Data("#EXTM3U\r\n".utf8))
          else { throw MediaLoadFailure.decoding }
          // The playlist entry point has been checked. HLS's embedded resources are not
          // isolated by the main-reference origin policy, as with embedded Web resources.
          playbackURL = finalURL
        }
        startPlayer(url: playbackURL, token: token, continuation: stream.continuation)
      }
    } catch {
      if self.token == token, !Task.isCancelled {
        let failure = delegate.rejected ? WebFailure.policyDenied : Self.failure(error)
        stream.continuation.yield(.webFailed(token, failure))
      }
    }
    session.finishTasksAndInvalidate()
    if self.token == token { self.session = nil }
    return stream.stream
  }

  private func authorize(_ address: String, token: OperationToken) -> Bool {
    guard self.token == token, let generation = token.webGeneration else { return false }
    return send?(.mediaReferenceRequested(url: address, generation: generation))
      == .navigation(.allow)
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
  }

  public func removeDownloadedVideos() { videos.removeAll() }

  public func releaseSurface() {
    let playable = player?.currentItem?.status == .readyToPlay && !playbackFailed
    token = nil
    session?.invalidateAndCancel()
    session = nil
    statusObservation?.invalidate()
    statusObservation = nil
    for observer in notificationObservers { NotificationCenter.default.removeObserver(observer) }
    notificationObservers = []
    player?.pause()
    player?.replaceCurrentItem(with: nil)
    player = nil
    canvas.clear()
    canvas.removeFromSuperview()
    if let playingVideo { videos.finishPlayback(of: playingVideo, reusable: playable) }
    playingVideo = nil
    playbackFailed = false
    continuation?.finish()
    continuation = nil
  }
}

private enum MediaLoadFailure: Error { case response, policy, decoding }

@MainActor
private final class MediaRedirectDelegate: NSObject, URLSessionTaskDelegate {
  let authorize: @MainActor (String) -> Bool
  private(set) var rejected = false
  init(authorize: @escaping @MainActor (String) -> Bool) { self.authorize = authorize }

  nonisolated func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest
  ) async -> URLRequest? {
    let address = request.url?.absoluteString ?? ""
    let accepted = await MainActor.run {
      let accepted = self.authorize(address)
      if !accepted { self.rejected = true }
      return accepted
    }
    return accepted ? request : nil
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
    func showImage(_ data: Data) -> Bool {
      guard let image = NSImage(data: data), image.isValid else { return false }
      imageView.image = image
      return true
    }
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
    func showImage(_ data: Data) -> Bool {
      guard let image = UIImage(data: data) else { return false }
      imageView.image = image
      return true
    }
    func clear() {
      imageView.image = nil
      playerLayer.player = nil
    }
  }
#endif
