#if os(iOS)
  import Foundation
  import KioskCore
  import KioskRuntime
  import Synchronization
  import WatchConnectivity

  @MainActor
  final class PhoneWatchConnectivity: WatchPhonePort {
    private var delegate: PhoneWatchDelegate?
    private let session: WCSession?
    init() { session = WCSession.isSupported() ? .default : nil }

    func start(operation: OperationToken) -> AsyncStream<Event> {
      stop()
      guard let session else {
        return AsyncStream {
          $0.yield(.watchPhoneConnectionChanged(operation, active: false, reachable: false))
          $0.finish()
        }
      }
      let delegate = PhoneWatchDelegate(operation: operation)
      self.delegate = delegate
      session.delegate = delegate
      session.activate()
      return delegate.events
    }

    func publish(_ snapshot: WatchPhoneSnapshot) {
      guard let session, session.activationState == .activated,
        let data = try? JSONEncoder().encode(snapshot), data.count <= 64 * 1024
      else { return }
      try? session.updateApplicationContext(["plinth": data])
    }

    func reply(receiptID: UUID, _ reply: WatchPhoneReply) {
      delegate?.reply(receiptID: receiptID, reply)
    }

    func stop() {
      session?.delegate = nil
      delegate?.finish()
      delegate = nil
    }
  }

  // WatchConnectivity supplies an asynchronous reply block without a Sendable annotation.
  // This wrapper owns it, serializes every access, and invokes it at most once. No other
  // non-Sendable state crosses the delegate queue.
  nonisolated private final class WatchMessageReply: @unchecked Sendable {
    private let lock = NSLock()
    private var completion: ((Data) -> Void)?
    init(_ completion: @escaping (Data) -> Void) { self.completion = completion }
    func complete(_ reply: WatchPhoneReply) {
      let data = (try? JSONEncoder().encode(reply)) ?? Data()
      let current = lock.withLock {
        let current = completion
        completion = nil
        return current
      }
      current?(data)
    }
  }

  @MainActor
  private final class PhoneWatchDelegate: NSObject, WCSessionDelegate {
    private struct Pending: Sendable {
      var closed = false
      var replies: [UUID: WatchMessageReply] = [:]
    }
    nonisolated private let pending = Mutex(Pending())
    nonisolated private let operation: OperationToken
    nonisolated private let continuation: AsyncStream<Event>.Continuation
    let events: AsyncStream<Event>

    init(operation: OperationToken) {
      self.operation = operation
      let stream = AsyncStream<Event>.makeStream()
      events = stream.stream
      continuation = stream.continuation
    }
    func reply(receiptID: UUID, _ reply: WatchPhoneReply) {
      let callback = pending.withLock { $0.replies.removeValue(forKey: receiptID) }
      callback?.complete(reply)
    }
    func finish() {
      let callbacks = pending.withLock { value in
        value.closed = true
        let callbacks = Array(value.replies.values)
        value.replies.removeAll()
        return callbacks
      }
      for callback in callbacks { callback.complete(.unavailable) }
      continuation.finish()
    }
    nonisolated func session(
      _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
      error: (any Error)?
    ) { connectionChanged(session) }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
      connectionChanged(session)
    }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) { connectionChanged(session) }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) { connectionChanged(session) }
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
      guard !pending.withLock({ $0.closed }) else { return }
      connectionChanged(session)
      session.activate()
    }
    nonisolated private func connectionChanged(_ session: WCSession) {
      continuation.yield(
        .watchPhoneConnectionChanged(
          operation,
          active: session.activationState == .activated && session.isPaired
            && session.isWatchAppInstalled,
          reachable: session.isReachable))
    }
    nonisolated func session(
      _ session: WCSession, didReceiveMessageData data: Data,
      replyHandler: @escaping (Data) -> Void
    ) {
      let callback = WatchMessageReply(replyHandler)
      guard data.count <= 16 * 1024,
        let request = try? JSONDecoder().decode(WatchRequest.self, from: data)
      else {
        callback.complete(.unavailable)
        return
      }
      let receiptID = UUID()
      let accepted = pending.withLock { value in
        guard !value.closed, value.replies.count < 64 else { return false }
        value.replies[receiptID] = callback
        return true
      }
      guard accepted else {
        callback.complete(.unavailable)
        return
      }
      continuation.yield(
        .watchPhoneRequestReceived(operation, receiptID: receiptID, request, receivedAt: Date()))
    }
  }
#endif
