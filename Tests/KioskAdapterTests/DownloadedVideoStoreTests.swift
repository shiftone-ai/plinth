import Foundation
import KioskRuntime
import Testing

@MainActor
struct DownloadedVideoStoreTests {
  @Test func videosSurviveARestartOfTheExhibitionAndTheProcess() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let store = DownloadedVideoStore(directory: fixture.videos)
    store.beginSequence(addresses: ["a"])
    let validator = DownloadedVideoStore.Validator(entityTag: "\"one\"", lastModified: "then")
    let file = try store.store(fixture.download(bytes: 4), for: "a", validator: validator)
    #expect(!store.needsUpdateCheck("a"))
    store.beginSequence(addresses: ["a"])
    #expect(store.needsUpdateCheck("a"))
    let relaunched = DownloadedVideoStore(directory: fixture.videos)
    #expect(relaunched.file(for: "a")?.lastPathComponent == file.lastPathComponent)
    #expect(relaunched.validator(for: "a") == validator)
    #expect(relaunched.needsUpdateCheck("a"))
  }

  @Test func videosOutsideTheSequenceThenTheLeastRecentlyUsedAreRemovedFirst() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let store = DownloadedVideoStore(directory: fixture.videos, maximumRetainedBytes: 12)
    for address in ["a", "b", "outside"] {
      _ = try store.store(fixture.download(bytes: 4), for: address)
    }
    store.beginSequence(addresses: ["a", "b", "c", "d"])
    store.markUsed("a")
    store.markUsed("outside")
    _ = try store.store(fixture.download(bytes: 4), for: "c")
    #expect(["a", "b", "c", "outside"].filter { store.file(for: $0) != nil } == ["a", "b", "c"])
    _ = try store.store(fixture.download(bytes: 4), for: "d")
    #expect(["a", "b", "c", "d"].filter { store.file(for: $0) != nil } == ["a", "c", "d"])
  }

  @Test func aVideoTheSystemRemovedDoesNotCountTowardTheLimit() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let store = DownloadedVideoStore(directory: fixture.videos, maximumRetainedBytes: 12)
    var files: [String: URL] = [:]
    for address in ["a", "b", "purged"] {
      files[address] = try store.store(fixture.download(bytes: 4), for: address)
    }
    try FileManager.default.removeItem(at: #require(files["purged"]))
    _ = try store.store(fixture.download(bytes: 4), for: "c")
    #expect(["a", "b", "c"].filter { store.file(for: $0) != nil } == ["a", "b", "c"])
  }

  @Test func capacityIsReadFromTheVolumeBeforeTheFirstVideoIsStored() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let store = DownloadedVideoStore(directory: fixture.videos)
    #expect(store.hasCapacity(for: 1))
    #expect(!store.hasCapacity(for: .max))
  }

  @Test func theVideosOnDisplayAndNextStayUntilTheyAreNoLongerNeeded() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let store = DownloadedVideoStore(directory: fixture.videos, maximumRetainedBytes: 4)
    store.currentAddress = "a"
    store.nextAddress = "b"
    for address in ["a", "b"] { _ = try store.store(fixture.download(bytes: 4), for: address) }
    #expect(store.file(for: "a") != nil)
    #expect(store.file(for: "b") != nil)
    store.currentAddress = nil
    #expect(store.file(for: "a") == nil)
    #expect(store.file(for: "b") != nil)
  }

  @Test func aVideoOverTheLimitIsRemovedAfterItsTurnAndEarlierVideosStay() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let store = DownloadedVideoStore(directory: fixture.videos, maximumRetainedBytes: 10)
    let first = try store.store(fixture.download(bytes: 6), for: "a")
    store.currentAddress = "b"
    let second = try store.store(fixture.download(bytes: 11), for: "b")
    #expect(store.file(for: "b") == second)
    store.currentAddress = nil
    #expect(store.file(for: "b") == nil)
    #expect(!FileManager.default.fileExists(atPath: second.path))
    #expect(store.file(for: "a") == first)
  }

  @Test func aPreviewDoesNotUseTheVideosOfTheExhibition() throws {
    let fixture = try Fixture()
    let namespace = "plinth-video-store-\(UUID())"
    defer {
      fixture.remove()
      try? FileManager.default.removeItem(
        at: URL.cachesDirectory.appendingPathComponent(namespace))
    }
    let exhibition = DownloadedVideoStore(storageNamespace: namespace, preview: false)
    let file = try exhibition.store(fixture.download(bytes: 4), for: "a")
    let preview = DownloadedVideoStore(storageNamespace: namespace, preview: true)
    #expect(preview.file(for: "a") == nil)
    #expect(exhibition.file(for: "a") == file)
  }
}

private struct Fixture {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(
    "plinth-video-store-\(UUID())")
  var videos: URL { root.appendingPathComponent("videos") }

  init() throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
  }

  func download(bytes: Int) throws -> URL {
    let file = root.appendingPathComponent("\(UUID()).tmp")
    try Data(repeating: 0, count: bytes).write(to: file)
    return file
  }

  func remove() { try? FileManager.default.removeItem(at: root) }
}
