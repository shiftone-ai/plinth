#if os(watchOS)
  import Foundation
  import KioskCore
  import WatchConnectivity

  @MainActor
  final class WatchConnectivityAdapter {
    private let session = WCSession.default
    private var delegate: WatchConnectivityDelegate?
    func start(_ operation: OperationToken) -> AsyncStream<WatchClientEvent> {
      stop()
      let delegate = WatchConnectivityDelegate(operation: operation)
      self.delegate = delegate
      session.delegate = delegate
      session.activate()
      return delegate.events
    }
    func send(_ request: WatchRequest, operation: OperationToken) {
      guard let continuation = delegate?.continuation else { return }
      guard session.activationState == .activated, session.isReachable,
        let data = try? JSONEncoder().encode(request), data.count <= 16 * 1024
      else {
        continuation.yield(.sendFailed(operation, requestID: request.id))
        return
      }
      let replyHandler: @Sendable (Data) -> Void = { data in
        guard data.count <= 64 * 1024,
          let reply = try? JSONDecoder().decode(WatchPhoneReply.self, from: data)
        else {
          continuation.yield(.sendFailed(operation, requestID: request.id))
          return
        }
        continuation.yield(.reply(operation, requestID: request.id, reply))
      }
      let errorHandler: @Sendable (any Error) -> Void = { _ in
        continuation.yield(.sendFailed(operation, requestID: request.id))
      }
      session.sendMessageData(data, replyHandler: replyHandler, errorHandler: errorHandler)
    }
    func stop() {
      session.delegate = nil
      delegate?.continuation.finish()
      delegate = nil
    }
  }

  @MainActor
  private final class WatchConnectivityDelegate: NSObject, WCSessionDelegate {
    nonisolated let continuation: AsyncStream<WatchClientEvent>.Continuation
    nonisolated private let operation: OperationToken
    let events: AsyncStream<WatchClientEvent>
    init(operation: OperationToken) {
      self.operation = operation
      let stream = AsyncStream<WatchClientEvent>.makeStream()
      continuation = stream.continuation
      events = stream.stream
    }
    nonisolated func session(
      _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
      error: (any Error)?
    ) {
      connectionChanged(session)
      receiveContext(session.receivedApplicationContext)
    }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
      connectionChanged(session)
    }
    nonisolated private func connectionChanged(_ session: WCSession) {
      continuation.yield(
        .connectionChanged(
          operation,
          active: session.activationState == .activated, reachable: session.isReachable))
    }
    nonisolated func session(
      _ session: WCSession, didReceiveApplicationContext context: [String: Any]
    ) {
      receiveContext(context)
    }
    nonisolated private func receiveContext(_ context: [String: Any]) {
      guard let data = context["plinth"] as? Data, data.count <= 64 * 1024,
        let snapshot = try? JSONDecoder().decode(WatchPhoneSnapshot.self, from: data)
      else { return }
      continuation.yield(.context(operation, snapshot))
    }
  }
#endif
