import AppKit
import Foundation
import KioskCore
import Testing
import WebKit

@Suite(.enabled(if: ProcessInfo.processInfo.environment["PLINTH_NATIVE_TESTS"] == "1"), .serialized)
@MainActor
struct NativeWebsiteDataTests {
  @Test(.timeLimit(.minutes(1)), arguments: [ResetMode.retainWebsiteData, .newVisitorSession])
  func stopsAndStartsWithTheSelectedDataMode(mode: ResetMode) async throws {
    guard #available(macOS 15.0, *) else { return }
    let server = try FixtureServer()
    defer { server.stop() }
    try await server.start()
    let storeID = UUID()
    defer { removeStore(storeID) }
    let key = "fixture"
    let harness = makeHarness(storeID)
    defer { harness.shutdown() }
    var events = harness.events.makeAsyncIterator()
    start(harness, origin: server.origin, mode: mode)
    let first = try await finished(harness, &events)
    try #require(try await siteData(in: first, key: key, save: true) == saved)

    try stopExhibition(harness)
    #expect(harness.adapter.webView == nil)
    #expect(
      harness.runtime.send(.startExhibitionRequested, from: .settings).reply == .accepted)
    let resumed = try await finished(harness, &events)
    #expect(resumed !== first)
    let values = try await siteData(in: resumed, key: key)
    #expect(values == (mode == .retainWebsiteData ? saved : empty))
  }

  @Test(.timeLimit(.minutes(1)))
  func keepsSiteDataAfterRuntimeProcessExits() async throws {
    guard #available(macOS 15.0, *) else { return }
    let server = try FixtureServer()
    defer { server.stop() }
    try await server.start()
    let origin = server.origin
    let storeID = UUID()
    defer { removeStore(storeID) }
    let key = "fixture"
    _ = try await #require(processExitsWith: .success) {
      [origin = origin as String, storeID = storeID as UUID, key = key as String] in
      try await NativeWebsiteDataTests().writeAndShutDown(
        origin: origin, storeID: storeID, key: key)
    }

    let harness = makeHarness(storeID)
    defer { harness.shutdown() }
    var events = harness.events.makeAsyncIterator()
    start(harness, origin: origin)
    let resumed = try await finished(harness, &events)
    let values = try await siteData(in: resumed, key: key)
    #expect(values == saved)
  }

  @Test(.timeLimit(.minutes(1)))
  func cancelledUnlockDoesNotRestoreThePreviousVisitorData() async throws {
    guard #available(macOS 15.0, *) else { return }
    let server = try FixtureServer()
    defer { server.stop() }
    try await server.start()
    let storeID = UUID()
    defer { removeStore(storeID) }
    let harness = makeHarness(storeID)
    defer { harness.shutdown() }
    var events = harness.events.makeAsyncIterator()
    start(harness, origin: server.origin)
    let first = try await finished(harness, &events)
    try #require(try await siteData(in: first, key: "previous", save: true) == saved)

    try #require(harness.runtime.send(.unlockRequested, from: .platform).reply == .accepted)
    try #require(harness.runtime.send(.unlockCancelled, from: .unlock).reply == .accepted)
    let reset = try await finished(harness, &events)
    let afterReset = try await siteData(in: reset, key: "previous")
    #expect(afterReset == empty)
    try #require(try await siteData(in: reset, key: "current", save: true) == saved)

    try stopExhibition(harness)
    #expect(
      harness.runtime.send(.startExhibitionRequested, from: .settings).reply == .accepted)
    let resumed = try await finished(harness, &events)
    let previous = try await siteData(in: resumed, key: "previous")
    let current = try await siteData(in: resumed, key: "current")
    #expect(previous == empty)
    #expect(current == saved)
  }

  @available(macOS 15.0, *)
  private func writeAndShutDown(origin: String, storeID: UUID, key: String) async throws {
    let harness = makeHarness(storeID)
    defer { harness.shutdown() }
    var events = harness.events.makeAsyncIterator()
    start(harness, origin: origin)
    let first = try await finished(harness, &events)
    guard try await siteData(in: first, key: key, save: true) == saved else {
      throw FixtureFailure.save
    }
    try stopExhibition(harness)
    guard harness.runtime.send(.terminateRequested, from: .platform).reply == .accepted else {
      throw FixtureFailure.terminate
    }
  }

  private func makeHarness(_ storeID: UUID) -> NativeWebHarness {
    NativeWebHarness { WKWebsiteDataStore(forIdentifier: storeID) }
  }

  private func removeStore(_ storeID: UUID) {
    WKWebsiteDataStore.remove(forIdentifier: storeID) { _ in }
  }

  private func start(
    _ harness: NativeWebHarness, origin: String, mode: ResetMode = .retainWebsiteData
  ) {
    _ = NSApplication.shared
    let profile = KioskProfile(
      startURL: origin + "/home",
      navigation: .init(rules: [], allowsHTTP: true),
      resetMode: mode)
    harness.runtime.send(
      .bootstrapped(profile: profile, credentialsConfigured: true, displayCount: 1), from: .root)
  }

  private func stopExhibition(_ harness: NativeWebHarness) throws {
    try #require(harness.runtime.send(.unlockRequested, from: .platform).reply == .accepted)
    let unlockID = try #require(harness.runtime.snapshot.root.unlockID)
    harness.runtime.send(.authenticationVerified(unlockID: unlockID), from: .administration)
    try #require(harness.runtime.snapshot.root.mode == .administration)
  }

  @available(macOS 15.0, *)
  private func finished(
    _ harness: NativeWebHarness, _ events: inout AsyncStream<Event>.Iterator
  ) async throws -> WKWebView {
    while let event = await events.next(isolation: MainActor.shared) {
      if case .webFinished = event { return try #require(harness.adapter.webView) }
      if case .webFailed = event { throw FixtureFailure.load }
    }
    throw FixtureFailure.load
  }

  private let saved = ["local", "indexed", "cookie"]
  private let empty = ["", "", ""]

  private func siteData(in view: WKWebView, key: String, save: Bool = false) async throws
    -> [String]
  {
    let data = try await view.callAsyncJavaScript(
      """
      if (save) {
        localStorage.setItem(key, 'local');
        document.cookie = key + '=cookie; Path=/; Max-Age=3600';
      }
      const indexed = await new Promise((resolve, reject) => {
        const request = indexedDB.open(key, 1);
        request.onupgradeneeded = () => request.result.createObjectStore('fixture');
        request.onerror = () => reject(request.error);
        request.onsuccess = () => {
          const database = request.result;
          const transaction = database.transaction('fixture', save ? 'readwrite' : 'readonly');
          const store = transaction.objectStore('fixture');
          if (save) store.put('indexed', 'key');
          const read = store.get('key');
          transaction.oncomplete = () => { database.close(); resolve(read.result); };
          transaction.onabort = () => { database.close(); reject(transaction.error); };
        };
      });
      const cookie = document.cookie.split('; ').find(value => value.startsWith(key + '='));
      return [localStorage.getItem(key) ?? '', indexed ?? '', cookie?.split('=')[1] ?? ''];
      """,
      arguments: ["key": key, "save": save], in: nil, contentWorld: .page)
    return try #require(data as? [String])
  }

  private enum FixtureFailure: Error { case load, save, terminate }
}
