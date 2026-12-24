import Foundation
import KioskRuntime
import Testing

@MainActor
struct DownloadedVideoStoreTests {
  @Test func aPlayedVideoIsReusedUntilAllVideosAreRemoved() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let store = DownloadedVideoStore(directory: fixture.videos)
    let file = try store.store(fixture.download(bytes: 4), for: "a")
    store.finishPlayback(of: "a", reusable: true)
    #expect(store.file(for: "a") == file)
    #expect(try Data(contentsOf: file).count == 4)
    store.removeAll()
    #expect(store.file(for: "a") == nil)
    #expect(!FileManager.default.fileExists(atPath: file.path))
  }

  @Test func aVideoThatCannotBePlayedIsRemoved() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let store = DownloadedVideoStore(directory: fixture.videos)
    let file = try store.store(fixture.download(bytes: 4), for: "a")
    store.finishPlayback(of: "a", reusable: false)
    #expect(store.file(for: "a") == nil)
    #expect(!FileManager.default.fileExists(atPath: file.path))
  }

  @Test func aVideoOverTheLimitIsRemovedAfterPlaybackAndEarlierVideosStay() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let store = DownloadedVideoStore(directory: fixture.videos, maximumRetainedBytes: 10)
    let first = try store.store(fixture.download(bytes: 6), for: "a")
    store.finishPlayback(of: "a", reusable: true)
    let second = try store.store(fixture.download(bytes: 5), for: "b")
    #expect(store.file(for: "b") == second)
    store.finishPlayback(of: "b", reusable: true)
    #expect(store.file(for: "b") == nil)
    #expect(!FileManager.default.fileExists(atPath: second.path))
    #expect(store.file(for: "a") == first)
  }

  @Test func videosLeftByAnEarlierProcessAreRemoved() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let left = try DownloadedVideoStore(directory: fixture.videos).store(
      fixture.download(bytes: 4), for: "a")
    _ = DownloadedVideoStore(directory: fixture.videos)
    #expect(!FileManager.default.fileExists(atPath: left.path))
  }

  @Test func startingAndStoppingAPreviewKeepsTheVideosOfARunningExhibition() throws {
    let fixture = try Fixture()
    let namespace = "plinth-video-store-\(UUID())"
    defer {
      fixture.remove()
      try? FileManager.default.removeItem(
        at: FileManager.default.temporaryDirectory.appendingPathComponent(namespace))
    }
    let exhibition = DownloadedVideoStore(storageNamespace: namespace, preview: false)
    let file = try exhibition.store(fixture.download(bytes: 4), for: "a")
    let preview = DownloadedVideoStore(storageNamespace: namespace, preview: true)
    #expect(exhibition.file(for: "a") == file)
    preview.removeAll()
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
