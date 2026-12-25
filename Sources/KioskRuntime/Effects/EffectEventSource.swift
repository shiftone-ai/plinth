import KioskCore

/// Buffers facts under the chosen policy until the owning Effect consumes them.
@MainActor
public final class EffectEventSource {
  public typealias Continuation = AsyncStream<Event>.Continuation

  public let events: AsyncStream<Event>
  /// Receives `.finished` when the producer ends and `.cancelled` when the owning Effect is cancelled.
  public var onTermination: (@MainActor (Continuation.Termination) -> Void)?
  private let continuation: Continuation

  public init(bufferingPolicy: Continuation.BufferingPolicy) {
    (events, continuation) = AsyncStream.makeStream(
      of: Event.self, bufferingPolicy: bufferingPolicy)
    continuation.onTermination = { [weak self] termination in
      Task { @MainActor [weak self] in self?.onTermination?(termination) }
    }
  }

  public func send(_ event: Event) { continuation.yield(event) }

  public func stop() { continuation.finish() }

  isolated deinit { continuation.finish() }
}
