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
  private var previousOptions: NSApplication.PresentationOptions?
  private var previousFrame: NSRect?
  private var previousStyle: NSWindow.StyleMask?
  private var previousMovable: Bool?
  private var appliedPresentation: (request: PresentationRequest, frame: NSRect)?
  private var shields: [DisplayShieldWindow] = []
  private var idleSleepActivity: NSObjectProtocol?
  private let pointer = MacPointerAdapter()
  public var pointerEvents: ((Event) -> Void)? {
    didSet { pointer.send = pointerEvents }
  }
  public init(
    window: NSWindow, preview: Bool, displays: any DisplayReadingPort = DisplayAdapter(),
    unlockTitle: @escaping @MainActor () -> String = { L10n.string("Administrator unlock") }
  ) {
    self.window = window
    self.preview = preview
    self.displays = displays
    self.unlockTitle = unlockTitle
  }

  public func apply(_ request: PresentationRequest) -> Bool {
    guard displays.count > 0,
      let frame = displays.frame(for: request.displayID)
    else { return false }
    // Foreground recovery can retain the same kiosk presentation.
    if let appliedPresentation {
      return appliedPresentation.request == request && appliedPresentation.frame == frame
    }
    previousFrame = window.frame
    previousStyle = window.styleMask
    previousMovable = window.isMovable
    if !preview && request.mode == .fixedFullscreen {
      previousOptions = NSApplication.shared.presentationOptions
      NSApplication.shared.presentationOptions = Self.fixedFullscreenOptions
      window.styleMask = [.borderless]
      window.isMovable = false
      window.setFrame(frame, display: true)
      window.level = .mainMenu
      pointer.start(frame: frame, displayID: request.displayID)
      for display in displays.availableDisplays where display.id != request.displayID {
        guard let shieldFrame = displays.frame(for: display.id), shieldFrame != frame else {
          continue
        }
        let shield = DisplayShieldWindow(
          frame: shieldFrame, unlockTitle: display.builtIn ? unlockTitle() : nil)
        shields.append(shield)
        shield.orderFrontRegardless()
      }
    }
    window.acceptsMouseMovedEvents = true
    appliedPresentation = (request, frame)
    return true
  }

  public func reactivate() {
    guard !preview else { return }
    NSApplication.shared.activate(ignoringOtherApps: true)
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
  public func confinePointer(_ point: SurfacePoint) -> Bool { pointer.confine(point) }

  public func setIdleSleepDisabled(_ disabled: Bool) {
    if disabled {
      guard idleSleepActivity == nil else { return }
      idleSleepActivity = ProcessInfo.processInfo.beginActivity(
        options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled],
        reason: "Plinth exhibition")
    } else if let idleSleepActivity {
      ProcessInfo.processInfo.endActivity(idleSleepActivity)
      self.idleSleepActivity = nil
    }
  }

  public func release() {
    setIdleSleepDisabled(false)
    pointer.stop()
    for shield in shields {
      shield.orderOut(nil)
      shield.close()
    }
    shields.removeAll()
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
