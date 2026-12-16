import AppKit
import KioskCore
import KioskLocalization
import KioskRuntime

@MainActor
public final class PresentationAdapter: PresentationPort {
  private let window: NSWindow
  private let preview: Bool
  private let displays: any DisplayReadingPort
  private let unlockTitle: @MainActor () -> String
  private let makeShieldWebManagement: @MainActor () -> NSView?
  private var previousOptions: NSApplication.PresentationOptions?
  private var previousFrame: NSRect?
  private var previousStyle: NSWindow.StyleMask?
  private var previousMovable: Bool?
  private var appliedPresentation: PresentationRequest?
  private var shields: [DisplayShieldWindow] = []
  private var idleSleepActivity: NSObjectProtocol?
  private let pointer = MacPointerAdapter()
  public var pointerEvents: ((Event) -> Void)? {
    didSet { pointer.send = pointerEvents }
  }
  public init(
    window: NSWindow, preview: Bool, displays: any DisplayReadingPort = DisplayAdapter(),
    unlockTitle: @escaping @MainActor () -> String = { L10n.string("Administrator unlock") },
    makeShieldWebManagement: @escaping @MainActor () -> NSView? = { nil }
  ) {
    self.window = window
    self.preview = preview
    self.displays = displays
    self.unlockTitle = unlockTitle
    self.makeShieldWebManagement = makeShieldWebManagement
  }

  public func apply(_ request: PresentationRequest) -> Bool {
    guard displays.count > 0, let frame = displays.frame(for: request.displayID),
      preparePresentation(request)
    else { return false }
    if !preview && request.mode == .fixedFullscreen {
      arrangeWindows(frame: frame, displayID: request.displayID)
    }
    return true
  }

  public func applyMacDisplayWaiting(_ request: PresentationRequest) -> Bool {
    guard request.mode == .fixedFullscreen, let target = request.displayID,
      preparePresentation(request)
    else { return false }
    if !preview { arrangeStandbyWindows(excluding: target) }
    return true
  }

  private func preparePresentation(_ request: PresentationRequest) -> Bool {
    if let appliedPresentation, appliedPresentation != request { return false }
    if appliedPresentation == nil {
      previousFrame = window.frame
      previousStyle = window.styleMask
      previousMovable = window.isMovable
      if !preview && request.mode == .fixedFullscreen {
        previousOptions = NSApplication.shared.presentationOptions
        NSApplication.shared.presentationOptions = Self.fixedFullscreenOptions
        window.styleMask = [.borderless]
        window.isMovable = false
        window.level = .mainMenu
      }
    }
    appliedPresentation = request
    window.acceptsMouseMovedEvents = true
    return true
  }

  public func refreshMacPresentation() {
    guard !preview, let request = appliedPresentation, request.mode == .fixedFullscreen else {
      return
    }
    if let frame = displays.frame(for: request.displayID) {
      arrangeWindows(frame: frame, displayID: request.displayID)
    } else {
      arrangeStandbyWindows(excluding: request.displayID)
    }
  }

  private func arrangeStandbyWindows(excluding target: String?) {
    pointer.stop()
    let available = displays.availableDisplays.filter { $0.id != target }
    let statusDisplay = available.first(where: { $0.builtIn }) ?? available.first
    if let statusDisplay, let frame = displays.frame(for: statusDisplay.id) {
      arrangeWindows(frame: frame, displayID: nil)
      window.makeKeyAndOrderFront(nil)
    } else {
      closeShields()
    }
  }

  private func arrangeWindows(frame: NSRect, displayID: String?) {
    window.setFrame(frame, display: true)
    if let displayID { pointer.start(frame: frame, displayID: displayID) }
    closeShields()
    for display in displays.availableDisplays where display.id != displayID {
      guard let shieldFrame = displays.frame(for: display.id), shieldFrame != frame else {
        continue
      }
      let shield = DisplayShieldWindow(
        frame: shieldFrame, unlockTitle: display.builtIn ? unlockTitle() : nil,
        webManagement: display.id == appliedPresentation?.displayID
          ? nil : makeShieldWebManagement())
      shields.append(shield)
      shield.orderFrontRegardless()
    }
  }

  public func reactivate() {
    guard !preview else { return }
    if !NSApplication.shared.isActive {
      NSApplication.shared.activate(ignoringOtherApps: true)
    }
    window.makeKeyAndOrderFront(nil)
    for shield in shields { shield.orderFrontRegardless() }
  }

  private static var fixedFullscreenOptions: NSApplication.PresentationOptions {
    var options: NSApplication.PresentationOptions = [
      .hideDock, .hideMenuBar, .disableAppleMenu, .disableProcessSwitching, .disableForceQuit,
      .disableSessionTermination, .disableHideApplication,
    ]
    if #available(macOS 27.0, *) { options.insert(.disableScreenCornerInteractions) }
    return options
  }

  public func prepareExternalScene(_ token: OperationToken) async -> Bool { false }
  public func cancelScenePreparation(_ token: OperationToken) {}
  public func confinePointer(_ point: SurfacePoint) -> Event? {
    if pointer.confine(point) { return nil }
    if let target = appliedPresentation?.displayID {
      let available = displays.availableDisplays
      if !available.contains(where: { $0.id == target }) {
        return .macDisplaysChanged(available)
      }
    }
    return .nativePointerConstraintFailed
  }

  public func setIdleSleepPolicy(_ policy: IdleSleepPolicy) {
    let previous = idleSleepActivity
    switch policy {
    case .unrestricted:
      idleSleepActivity = nil
    case .preventSystem, .preventSystemAndDisplay:
      var options: ProcessInfo.ActivityOptions = [.idleSystemSleepDisabled]
      if policy == .preventSystemAndDisplay { options.insert(.idleDisplaySleepDisabled) }
      idleSleepActivity = ProcessInfo.processInfo.beginActivity(
        options: options, reason: "Plinth exhibition")
    }
    if let previous { ProcessInfo.processInfo.endActivity(previous) }
  }

  private func closeShields() {
    for shield in shields {
      shield.orderOut(nil)
      shield.close()
    }
    shields.removeAll()
  }

  public func release() {
    setIdleSleepPolicy(.unrestricted)
    pointer.stop()
    closeShields()
    if let options = previousOptions { NSApplication.shared.presentationOptions = options }
    if let style = previousStyle { window.styleMask = style }
    if let movable = previousMovable { window.isMovable = movable }
    window.level = .normal
    if let frame = previousFrame { window.setFrame(frame, display: true) }
    previousOptions = nil
    previousFrame = nil
    previousStyle = nil
    previousMovable = nil
    appliedPresentation = nil
  }
}
