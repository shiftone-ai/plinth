import KioskCore

@MainActor
public protocol EffectExecuting: AnyObject {
  var resultSink: (@MainActor (Event, NodeID) -> Void)? { get set }
  func execute(_ effect: Effect)
  func stop()
}

@MainActor
public protocol EffectPort: AnyObject {
  func perform(_ effect: Effect) async -> Event?
  func events(for effect: Effect) async -> AsyncStream<Event>
  func cancel(_ token: OperationToken)
  func stop()
  func releasePointer()
  func setIdleSleepPolicy(_ policy: IdleSleepPolicy)
  func refreshMacPresentation()
  func confinePointer(_ point: SurfacePoint) -> Event?
  func stopWebServer()
}

extension EffectPort {
  public func events(for effect: Effect) async -> AsyncStream<Event> {
    await singleResultEvents(for: effect)
  }

  public func singleResultEvents(for effect: Effect) async -> AsyncStream<Event> {
    let result = await perform(effect)
    let (events, continuation) = AsyncStream.makeStream(of: Event.self)
    if let result { continuation.yield(result) }
    continuation.finish()
    return events
  }

  public func cancel(_ token: OperationToken) {}
  public func releasePointer() {}
  public func setIdleSleepPolicy(_ policy: IdleSleepPolicy) {}
  public func refreshMacPresentation() {}
  public func confinePointer(_ point: SurfacePoint) -> Event? { .nativePointerConstraintFailed }
  public func stopWebServer() {}
}
