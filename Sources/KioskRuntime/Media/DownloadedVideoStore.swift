import Foundation

/// Keeps downloaded videos for reuse until the exhibition stops.
@MainActor
public final class DownloadedVideoStore {
  private struct Video {
    let file: URL
    let bytes: Int
  }
  private let directory: URL
  private let maximumRetainedBytes: Int
  private var videos: [String: Video] = [:]

  /// Removes any videos an earlier process left in `directory`.
  public init(
    directory: URL = FileManager.default.temporaryDirectory.appendingPathComponent("plinth-videos"),
    maximumRetainedBytes: Int = 1024 * 1024 * 1024
  ) {
    self.directory = directory
    self.maximumRetainedBytes = maximumRetainedBytes
    removeAll()
  }

  /// Separates processes that can run at the same time as the exhibition.
  public convenience init(storageNamespace: String, preview: Bool) {
    self.init(
      directory: FileManager.default.temporaryDirectory
        .appendingPathComponent(storageNamespace, isDirectory: true)
        .appendingPathComponent(preview ? "preview-videos" : "videos", isDirectory: true))
  }

  public func file(for address: String) -> URL? {
    guard let file = videos[address]?.file, FileManager.default.fileExists(atPath: file.path)
    else { return nil }
    return file
  }

  /// Takes ownership of `download` by moving it into the store.
  public func store(_ download: URL, for address: String) throws -> URL {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let file = directory.appendingPathComponent("\(UUID()).mp4")
    try FileManager.default.moveItem(at: download, to: file)
    let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
    videos[address] = Video(file: file, bytes: attributes[.size] as? Int ?? 0)
    return file
  }

  /// Keeps the video only when it is reusable and all retained videos fit within the limit.
  public func finishPlayback(of address: String, reusable: Bool) {
    let retainedBytes = videos.values.reduce(0) { $0 + $1.bytes }
    guard !reusable || retainedBytes > maximumRetainedBytes,
      let video = videos.removeValue(forKey: address)
    else { return }
    try? FileManager.default.removeItem(at: video.file)
  }

  public func removeAll() {
    videos.removeAll()
    try? FileManager.default.removeItem(at: directory)
  }
}
