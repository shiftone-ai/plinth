import KioskCore

/// Buffers lossless facts until the owning Effect begins consuming them.
@MainActor
public final class EffectEventSource {
  public let events: AsyncStream<Event>
  public var onStop: (@MainActor () -> Void)?
  private var continuation: AsyncStream<Event>.Continuation?

  public init() {
    let (events, continuation) = AsyncStream.makeStream(of: Event.self)
    self.events = events
    self.continuation = continuation
  }

  public func send(_ event: Event) { continuation?.yield(event) }

  public func stop() {
    guard let continuation else { return }
    self.continuation = nil
    continuation.finish()
    let cleanup = onStop
    onStop = nil
    cleanup?()
  }

  isolated deinit { continuation?.finish() }
}
