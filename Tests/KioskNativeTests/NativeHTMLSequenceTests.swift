import AppKit
import Foundation
import KioskCore
import KioskRuntime
import Testing
import WebKit

@Suite(.enabled(if: ProcessInfo.processInfo.environment["PLINTH_NATIVE_TESTS"] == "1"), .serialized)
@MainActor
struct NativeHTMLSequenceTests {
  @Test(.timeLimit(.minutes(1)))
  @available(macOS 15.0, *)
  func rendersInlineHTMLBlocksExternalResourcesAndAdvancesToARealWebPage() async throws {
    _ = NSApplication.shared
    let server = try FixtureServer()
    try await server.start()
    defer { server.stop() }
    let clock = HTMLSequenceClock()
    let harness = NativeWebHarness(clock: clock)
    defer { harness.shutdown() }
    harness.adapter.host.frame = CGRect(x: 0, y: 0, width: 720, height: 480)
    let html = """
      <html><head><style>body{background:rgb(12,34,56);color:white}</style></head>
      <body><p id="greeting">Welcome to the exhibition</p>
      <script>
      window.attempts = Promise.all([
        fetch('\(server.origin)/html-fetch').then(() => 'loaded', () => 'blocked'),
        new Promise(resolve => {
          const image = document.createElement('img');
          image.onload = () => resolve('loaded'); image.onerror = () => resolve('blocked');
          image.src = '\(server.origin)/html-image.png'; document.body.append(image);
        }),
        new Promise(resolve => {
          const script = document.createElement('script');
          script.onload = () => resolve('loaded'); script.onerror = () => resolve('blocked');
          script.src = '\(server.origin)/html-script.js'; document.body.append(script);
        })
      ]);
      </script></body></html>
      """
    let profile = KioskProfile(
      items: [
        .init(kind: .html, content: html, advance: .after(seconds: 5)),
        .init(kind: .web, content: server.origin + "/home", advance: .after(seconds: 8)),
      ], navigation: .init(rules: [], allowsHTTP: true))
    var events = harness.events.makeAsyncIterator()
    harness.runtime.send(
      .bootstrapped(profile: profile, credentialsConfigured: true, displayCount: 1), from: .root)
    try await finished(&events)
    let htmlView = try #require(harness.adapter.webView)
    #expect(
      try await htmlView.evaluateJavaScript("document.getElementById('greeting').textContent")
        as? String == "Welcome to the exhibition")
    #expect(
      try await htmlView.evaluateJavaScript("getComputedStyle(document.body).backgroundColor")
        as? String == "rgb(12, 34, 56)")
    #expect(try await htmlView.evaluateJavaScript("document.compatMode") as? String == "CSS1Compat")
    let attempts =
      try await htmlView.callAsyncJavaScript(
        "return await window.attempts", arguments: [:], in: nil, contentWorld: .page) as? [String]
    #expect(attempts == ["blocked", "blocked", "blocked"])
    #expect(server.requestPaths.isEmpty)
    #expect(harness.runtime.snapshot.root.mode == .exhibiting)
    #expect(harness.runtime.snapshot.exhibition.itemDeadline == 5)
    #expect(harness.runtime.snapshot.exhibition.inputAvailable == false)
    clock.now = 5
    let deadline = try #require(harness.runtime.snapshot.exhibition.itemOperation)
    harness.runtime.send(.itemDeadlineReached(deadline), from: .idleClock)
    try await finished(&events)
    let webView = try #require(harness.adapter.webView)
    #expect(webView !== htmlView)
    #expect(webView.url?.absoluteString == server.origin + "/home")
    #expect(server.requestPaths.contains("/home"))
    #expect(harness.runtime.snapshot.exhibition.currentItemIndex == 1)
    #expect(harness.runtime.snapshot.exhibition.itemDeadline == 13)
    #expect(harness.runtime.snapshot.exhibition.inputAvailable)
    #expect(harness.runtime.snapshot.root.activeProfile == profile)
  }

  @available(macOS 15.0, *)
  private func finished(_ events: inout AsyncStream<Event>.Iterator) async throws {
    while let event = await events.next(isolation: MainActor.shared) {
      if case .webFinished = event { return }
      if case .webFailed(_, let reason) = event {
        Issue.record("WebKit failed: \(reason)")
        throw HTMLSequenceFailure.load
      }
    }
    throw HTMLSequenceFailure.load
  }
}

@MainActor
private final class HTMLSequenceClock: ClockPort {
  var now: Double = 0
}

private enum HTMLSequenceFailure: Error { case load }
