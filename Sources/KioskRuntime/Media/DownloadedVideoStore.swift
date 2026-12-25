import Foundation

/// Keeps downloaded videos across exhibitions and launches within a total size limit.
@MainActor
public final class DownloadedVideoStore {
  public nonisolated struct Validator: Codable, Equatable, Sendable {
    public let entityTag: String?
    public let lastModified: String?

    public init(entityTag: String? = nil, lastModified: String? = nil) {
      self.entityTag = entityTag
      self.lastModified = lastModified
    }
  }

  private nonisolated struct Video: Codable {
    let name: String
    let bytes: Int
    let validator: Validator
    var lastUse: UInt64
  }

  /// The video of the item on display, which is never removed to make room.
  public var currentAddress: String? { didSet { removeExcess() } }
  /// The video prepared for the next item, which is never removed to make room.
  public var nextAddress: String? { didSet { removeExcess() } }
  private let directory: URL
  private let maximumRetainedBytes: Int
  private let availableCapacity: (@MainActor () -> Int64?)?
  private var index: URL { directory.appendingPathComponent("index.json") }
  private var videos: [String: Video]
  private var sequence: Set<String> = []
  private var checkedAddresses: Set<String> = []

  /// Restores the videos an earlier process left in `directory`.
  public init(
    directory: URL, maximumRetainedBytes: Int = 1024 * 1024 * 1024,
    availableCapacity: (@MainActor () -> Int64?)? = nil
  ) {
    self.directory = directory
    self.maximumRetainedBytes = maximumRetainedBytes
    self.availableCapacity = availableCapacity
    videos = [:]
    videos = (try? JSONDecoder().decode([String: Video].self, from: Data(contentsOf: index))) ?? [:]
    removeUnlistedFiles()
    removeExcess()
  }

  /// Separates processes that can run at the same time as the exhibition.
  public convenience init(storageNamespace: String, preview: Bool) {
    self.init(
      directory: URL.cachesDirectory
        .appendingPathComponent(storageNamespace, isDirectory: true)
        .appendingPathComponent(preview ? "preview-videos" : "videos", isDirectory: true))
  }

  /// Names the videos of the exhibition that starts and requires each to be checked for updates.
  public func beginSequence(addresses: [String]) {
    sequence = Set(addresses)
    checkedAddresses = []
  }

  public func file(for address: String) -> URL? {
    guard let name = videos[address]?.name else { return nil }
    let file = directory.appendingPathComponent(name)
    return FileManager.default.fileExists(atPath: file.path) ? file : nil
  }

  public func validator(for address: String) -> Validator? { videos[address]?.validator }

  public func needsUpdateCheck(_ address: String) -> Bool { !checkedAddresses.contains(address) }

  public func finishUpdateCheck(of address: String) { checkedAddresses.insert(address) }

  public func hasCapacity(for bytes: Int64) -> Bool {
    let capacity = availableCapacity.map { $0() } ?? volumeCapacity()
    return capacity.map { bytes <= $0 } ?? true
  }

  private func volumeCapacity() -> Int64? {
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var volume = directory
    volume.removeAllCachedResourceValues()
    return try? volume.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
      .volumeAvailableCapacityForImportantUsage
  }

  /// Takes ownership of `download` by moving it into the store in place of an earlier version.
  public func store(_ download: URL, for address: String, validator: Validator = .init()) throws
    -> URL
  {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let file = directory.appendingPathComponent("\(UUID()).mp4")
    try FileManager.default.moveItem(at: download, to: file)
    let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
    remove(address)
    videos[address] = Video(
      name: file.lastPathComponent, bytes: attributes[.size] as? Int ?? 0, validator: validator,
      lastUse: nextUse)
    finishUpdateCheck(of: address)
    removeExcess()
    save()
    return file
  }

  public func markUsed(_ address: String) {
    let use = nextUse
    videos[address]?.lastUse = use
    save()
  }

  public func remove(_ address: String) {
    guard let video = videos.removeValue(forKey: address) else { return }
    checkedAddresses.remove(address)
    try? FileManager.default.removeItem(at: directory.appendingPathComponent(video.name))
    save()
  }

  private var nextUse: UInt64 { (videos.values.map(\.lastUse).max() ?? 0) + 1 }

  private func removeExcess() {
    for address in videos.keys where file(for: address) == nil { remove(address) }
    let removable = videos.filter { $0.key != currentAddress && $0.key != nextAddress }
    let oversized = removable.filter { $0.value.bytes > maximumRetainedBytes }
    for address in oversized.keys { remove(address) }
    var retainedBytes = videos.values.map(\.bytes).filter { $0 <= maximumRetainedBytes }
      .reduce(0, +)
    let byRemovalOrder = removable.filter { oversized[$0.key] == nil }.sorted {
      let (left, right) = (sequence.contains($0.key), sequence.contains($1.key))
      return left == right ? $0.value.lastUse < $1.value.lastUse : right
    }
    for (address, video) in byRemovalOrder where retainedBytes > maximumRetainedBytes {
      remove(address)
      retainedBytes -= video.bytes
    }
  }

  private func removeUnlistedFiles() {
    let listed = Set(videos.values.map(\.name)).union([index.lastPathComponent])
    let files =
      (try? FileManager.default.contentsOfDirectory(
        at: directory, includingPropertiesForKeys: nil)) ?? []
    for file in files where !listed.contains(file.lastPathComponent) {
      try? FileManager.default.removeItem(at: file)
    }
  }

  private func save() {
    try? JSONEncoder().encode(videos).write(to: index, options: .atomic)
  }
}
