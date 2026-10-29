import KioskLocalization

#if os(iOS)
  import KioskCore
  import SwiftUI
  import UIKit

  enum MobileTrackpadGesture {
    case move(CGPoint)
    case tap
    case press
    case release
    case cancelPress
    case scroll(CGPoint)
  }

  @MainActor
  private final class TouchCountObserver: UIGestureRecognizer {
    var onFirstTouch: ((CGPoint) -> Void)?
    var onMultipleTouches: (() -> Void)?
    private var tracking: Set<UITouch> = []
    private(set) var multiTouchSequence = false

    override func reset() {
      tracking.removeAll()
      super.reset()
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool {
      false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
      if tracking.isEmpty {
        multiTouchSequence = false
        if let touch = touches.first, let view { onFirstTouch?(touch.location(in: view)) }
      }
      tracking.formUnion(touches)
      if tracking.count > 1 {
        multiTouchSequence = true
        onMultipleTouches?()
        // Let UIKit reset the observer before the next touch sequence.
        state = .failed
      }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
      tracking.subtract(touches)
      if tracking.isEmpty { state = .failed }
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
      tracking.subtract(touches)
      onMultipleTouches?()
      state = .failed
    }
  }

  struct PassiveExternalControl: UIViewRepresentable {
    @Environment(\.locale) private var locale
    let enabled: Bool
    let allowsDrag: Bool
    let pointerCaptured: Bool
    let inputMode: ExternalInputMode
    let generation: UInt64
    let sendTrackpad: (MobileTrackpadGesture, UInt64) -> Void
    let send: (ExternalWebControl) -> Void
    func makeUIView(context: Context) -> MobileExternalControlView { MobileExternalControlView() }
    func updateUIView(_ view: MobileExternalControlView, context: Context) {
      view.isUserInteractionEnabled = enabled
      view.send = send
      view.allowsDrag = allowsDrag
      view.pointerCaptured = pointerCaptured
      view.inputMode = inputMode
      view.webGeneration = generation
      view.sendTrackpad = sendTrackpad
      view.accessibilityLabel = L10n.string("External display controls", locale: locale)
      view.accessibilityTraits =
        inputMode == .deviceTrackpad ? .allowsDirectInteraction : .none
    }
    static func dismantleUIView(_ view: MobileExternalControlView, coordinator: ()) {
      view.isUserInteractionEnabled = false
      view.send = nil
      view.sendTrackpad = nil
    }
  }

  /// Renders the device's input surface and emits typed intents; owns no browser state.
  @MainActor
  final class MobileExternalControlView: UIView {
    var send: ((ExternalWebControl) -> Void)?
    var sendTrackpad: ((MobileTrackpadGesture, UInt64) -> Void)?
    var webGeneration: UInt64 = 0 {
      didSet {
        if webGeneration != oldValue {
          cancelTrackpadPress()
          scrolling.stop()
        }
      }
    }
    private var touchGeneration: UInt64?
    private var touchStartPoint: CGPoint?
    var pointerCaptured = false
    var allowsDrag = false {
      didSet {
        guard oldValue != allowsDrag else { return }
        if !allowsDrag { cancelTrackpadPress() }
        dragGesture.isEnabled = allowsDrag || inputMode == .deviceTrackpad
      }
    }
    var inputMode: ExternalInputMode = .legacy {
      didSet {
        guard oldValue != inputMode else { return }
        cancelTrackpadPress()
        scrolling.twoFingerOnly = inputMode == .deviceTrackpad
        dragGesture.isEnabled = allowsDrag || inputMode == .deviceTrackpad
        oneFingerPan.isEnabled = inputMode == .deviceTrackpad
      }
    }
    private let scrolling = MobileScrollInputView()
    private let touchCount = TouchCountObserver()
    private lazy var oneFingerPan = UIPanGestureRecognizer(
      target: self, action: #selector(moveFinger(_:)))
    private lazy var dragGesture = UILongPressGestureRecognizer(
      target: self, action: #selector(drag(_:)))
    private var dragActive = false
    private var dragPressed = false
    private var lastDragPoint: CGPoint?
    override init(frame: CGRect) {
      super.init(frame: frame)
      backgroundColor = .black
      isAccessibilityElement = true
      accessibilityIdentifier = "external-control"
      addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hover(_:))))
      let tap = UITapGestureRecognizer(target: self, action: #selector(activate(_:)))
      tap.numberOfTouchesRequired = 1
      addGestureRecognizer(tap)
      dragGesture.minimumPressDuration = 0.25
      dragGesture.numberOfTouchesRequired = 1
      dragGesture.isEnabled = false
      addGestureRecognizer(dragGesture)
      touchCount.cancelsTouchesInView = false
      touchCount.onFirstTouch = { [weak self] point in
        guard let self else { return }
        self.touchGeneration = self.webGeneration
        self.touchStartPoint = point
      }
      touchCount.onMultipleTouches = { [weak self] in self?.cancelTrackpadPress() }
      addGestureRecognizer(touchCount)
      oneFingerPan.minimumNumberOfTouches = 1
      oneFingerPan.maximumNumberOfTouches = 1
      oneFingerPan.isEnabled = false
      oneFingerPan.require(toFail: dragGesture)
      addGestureRecognizer(oneFingerPan)
      scrolling.panGestureRecognizer.require(toFail: dragGesture)
      scrolling.begin = { [weak self] in self?.cancelTrackpadPress() }
      scrolling.send = { [weak self] delta in
        guard let self else { return }
        #if DEBUG
          if ProcessInfo.processInfo.environment["PLINTH_TEST_SCROLL_DIAGNOSTICS"] == "1",
            self.scrolling.isDecelerating
          {
            self.accessibilityValue = "momentum"
          }
        #endif
        if self.inputMode == .deviceTrackpad {
          self.emit(.scroll(delta))
        } else {
          self.send?(.scroll(dx: Double(delta.x), dy: Double(delta.y)))
        }
      }
      scrolling.isAccessibilityElement = false
      scrolling.accessibilityElementsHidden = true
      scrolling.accessibilityIdentifier = "external-scroll-input"
      addSubview(scrolling)
    }
    required init?(coder: NSCoder) { nil }

    private func point(_ location: CGPoint) -> SurfacePoint {
      .init(
        x: min(1, max(0, Double(location.x / max(1, bounds.width)))),
        y: min(1, max(0, Double(location.y / max(1, bounds.height)))))
    }
    @objc private func hover(_ recognizer: UIHoverGestureRecognizer) {
      guard inputMode == .legacy, !pointerCaptured else { return }
      guard recognizer.state == .began || recognizer.state == .changed else { return }
      send?(.move(point(recognizer.location(in: self))))
    }
    @objc private func drag(_ recognizer: UILongPressGestureRecognizer) {
      if inputMode == .deviceTrackpad {
        trackpadDrag(recognizer)
        return
      }
      let position = point(recognizer.location(in: self))
      switch recognizer.state {
      case .began: send?(.press(position))
      case .changed: send?(.move(position))
      case .ended: send?(.release(position))
      case .cancelled: send?(.cancelPress)
      default: break
      }
    }
    private func trackpadDrag(_ recognizer: UILongPressGestureRecognizer) {
      if touchCount.multiTouchSequence {
        cancelTrackpadPress()
        return
      }
      switch recognizer.state {
      case .began:
        dragActive = true
        let location = recognizer.location(in: self)
        lastDragPoint = location
        if allowsDrag {
          dragPressed = true
          emit(.press)
        } else if let touchStartPoint {
          let delta = CGPoint(
            x: location.x - touchStartPoint.x, y: location.y - touchStartPoint.y)
          if delta != .zero { emit(.move(delta)) }
        }
      case .changed where dragActive:
        let location = recognizer.location(in: self)
        if let lastDragPoint {
          emit(
            .move(
              CGPoint(
                x: location.x - lastDragPoint.x, y: location.y - lastDragPoint.y)))
        }
        lastDragPoint = location
      case .ended where dragActive:
        if let lastDragPoint {
          let location = recognizer.location(in: self)
          let delta = CGPoint(
            x: location.x - lastDragPoint.x, y: location.y - lastDragPoint.y)
          if delta != .zero { emit(.move(delta)) }
        }
        dragActive = false
        lastDragPoint = nil
        if dragPressed { emit(.release) }
        dragPressed = false
      case .cancelled, .failed: cancelTrackpadPress()
      default: break
      }
    }
    @objc private func activate(_ recognizer: UITapGestureRecognizer) {
      guard recognizer.state == .ended else { return }
      if inputMode == .deviceTrackpad {
        if !touchCount.multiTouchSequence { emit(.tap) }
      } else {
        send?(.activate(point(recognizer.location(in: self))))
      }
    }
    @objc private func moveFinger(_ recognizer: UIPanGestureRecognizer) {
      guard inputMode == .deviceTrackpad else { return }
      if touchCount.multiTouchSequence { return }
      if recognizer.state == .began { recognizer.setTranslation(.zero, in: self) }
      if recognizer.state == .changed {
        let delta = recognizer.translation(in: self)
        recognizer.setTranslation(.zero, in: self)
        if delta != .zero { emit(.move(delta)) }
      }
      if recognizer.state == .cancelled { cancelTrackpadPress() }
    }
    private func cancelTrackpadPress() {
      guard dragActive else { return }
      dragActive = false
      lastDragPoint = nil
      if dragPressed { emit(.cancelPress) }
      dragPressed = false
    }
    private func emit(_ gesture: MobileTrackpadGesture) {
      sendTrackpad?(gesture, touchGeneration ?? webGeneration)
    }
    override func layoutSubviews() {
      super.layoutSubviews()
      scrolling.frame = bounds
    }
    override var isUserInteractionEnabled: Bool {
      didSet {
        if !isUserInteractionEnabled {
          cancelTrackpadPress()
          scrolling.stop()
        }
      }
    }
  }

#endif
