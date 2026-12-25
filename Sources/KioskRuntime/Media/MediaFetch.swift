import Foundation
import KioskCore

#if os(macOS)
  import AppKit
  typealias MediaImage = NSImage
#else
  import UIKit
  typealias MediaImage = UIImage
#endif

enum MediaContent {
  case image(MediaImage)
  case video(URL)
  case stream(URL)
}

enum MediaLoadFailure: Error { case response, policy, decoding, capacity }

/// Retrieves one item, either ahead of its turn or for the item on display.
@MainActor
final class MediaFetch: NSObject, URLSessionDownloadDelegate {
  let item: ExhibitionItem
  let token: OperationToken
  var isOnDisplay: Bool
  private(set) var outcome: Result<MediaContent, any Error>?
  private(set) var cancelled = false
  private let authorize: @MainActor (String) -> Bool
  private let hasCapacity: @MainActor (Int64) -> Bool
  private var session: URLSession?
  private var completion: CheckedContinuation<(URL, HTTPURLResponse), any Error>?
  private var downloaded: Result<URL, any Error>?
  private var rejection: MediaLoadFailure?
  private var waiter: CheckedContinuation<Void, Never>?

  init(
    item: ExhibitionItem, token: OperationToken, isOnDisplay: Bool,
    authorize: @escaping @MainActor (String) -> Bool,
    hasCapacity: @escaping @MainActor (Int64) -> Bool
  ) {
    self.item = item
    self.token = token
    self.isOnDisplay = isOnDisplay
    self.authorize = authorize
    self.hasCapacity = hasCapacity
  }

  /// Returns a file the caller owns.
  func download(_ request: URLRequest) async throws -> (URL, HTTPURLResponse) {
    guard !cancelled else { throw CancellationError() }
    let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: .main)
    self.session = session
    return try await withCheckedThrowingContinuation { completion in
      self.completion = completion
      session.downloadTask(with: request).resume()
    }
  }

  func finish(_ outcome: Result<MediaContent, any Error>) {
    self.outcome = outcome
    waiter?.resume()
    waiter = nil
  }

  func waitUntilFinished() async {
    guard outcome == nil else { return }
    await withCheckedContinuation { waiter = $0 }
  }

  func cancel() {
    cancelled = true
    session?.invalidateAndCancel()
  }

  nonisolated func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest
  ) async -> URLRequest? {
    let address = request.url?.absoluteString ?? ""
    let accepted = await MainActor.run {
      let accepted = self.authorize(address)
      if !accepted { self.rejection = .policy }
      return accepted
    }
    return accepted ? request : nil
  }

  nonisolated func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
  ) {
    guard bytesWritten == totalBytesWritten else { return }
    MainActor.assumeIsolated {
      guard !isOnDisplay, !hasCapacity(totalBytesExpectedToWrite) else { return }
      rejection = .capacity
      downloadTask.cancel()
    }
  }

  nonisolated func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask,
    didFinishDownloadingTo location: URL
  ) {
    MainActor.assumeIsolated {
      downloaded = Result {
        let file = URL.temporaryDirectory.appendingPathComponent("\(UUID()).download")
        try FileManager.default.moveItem(at: location, to: file)
        return file
      }
    }
  }

  nonisolated func urlSession(
    _ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?
  ) {
    let response = task.response as? HTTPURLResponse
    MainActor.assumeIsolated { complete(response, error: error) }
  }

  private func complete(_ response: HTTPURLResponse?, error: (any Error)?) {
    session?.finishTasksAndInvalidate()
    session = nil
    let result = Result {
      if let rejection { throw rejection }
      if let error { throw error }
      guard let response, let downloaded else { throw MediaLoadFailure.response }
      return (try downloaded.get(), response)
    }
    if case .failure = result, let file = try? downloaded?.get() {
      try? FileManager.default.removeItem(at: file)
    }
    completion?.resume(with: result)
    completion = nil
  }
}
