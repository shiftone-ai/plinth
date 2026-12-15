import AppKit
import KioskCore
import KioskMacApp
import KioskRuntime
import Testing

@Suite(.enabled(if: ProcessInfo.processInfo.environment["PLINTH_NATIVE_TESTS"] == "1"))
@MainActor
struct NativePresentationTests {
  @Test func pointerCorrectionReportsADisconnectWithoutReportingASecondFailure() throws {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let monitor = DisplayDescriptor(id: "monitor", name: "External", builtIn: false)
    let laptop = DisplayDescriptor(id: "laptop", name: "Built-in", builtIn: true)
    let displays = PresentationDisplays([monitor])
    let presentation = PresentationAdapter(window: window, preview: true, displays: displays)
    try #require(presentation.apply(.init(displayID: monitor.id)))
    let service = "ai.shiftone.plinth.tests.\(UUID())"
    let port = NativeEffectPort(
      web: WebKitAdapter(), presentation: presentation,
      repository: ProfileRepository(fileURL: URL.temporaryDirectory.appending(path: service)),
      credentials: CredentialStore(service: service),
      biometrics: BiometricCredentialAdapter(
        service: service,
        enableReason: { "Enable administrator unlock with biometrics" },
        unlockReason: { "Unlock administrator settings" }),
      clock: MonotonicClock(), displays: displays)
    let executor = EffectExecutor(port: port)
    defer { executor.stop() }
    var events: [Event] = []
    presentation.pointerEvents = { events.append($0) }
    executor.resultSink = { event, source in
      #expect(source == .platform)
      events.append(event)
    }
    let correction = Effect(
      .init(owner: .root, operationID: 1), .confineNativePointer(.init(x: 0, y: 0)))
    executor.execute(correction)
    #expect(events == [.nativePointerConstraintFailed])

    displays.availableDisplays = [laptop]
    events.removeAll()
    executor.execute(correction)
    #expect(events == [.macDisplaysChanged([laptop])])
  }
}

@MainActor
private final class PresentationDisplays: DisplayReadingPort {
  var availableDisplays: [DisplayDescriptor]
  var count: Int { availableDisplays.count }
  let exhibitionFrame: CGRect? = CGRect(x: 0, y: 0, width: 800, height: 600)

  init(_ displays: [DisplayDescriptor]) {
    availableDisplays = displays
  }

  func frame(for displayID: String?) -> CGRect? {
    if let displayID, !availableDisplays.contains(where: { $0.id == displayID }) { return nil }
    return exhibitionFrame
  }
}
