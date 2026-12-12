#if os(watchOS)
  import Foundation
  import KioskCore
  import KioskPresentation
  import KioskRuntimeSupport
  import WatchKit

  @MainActor
  public final class WatchApplication: NSObject, WKApplicationDelegate {
    public let props = RenderPropsStore(Presenters.watch(WatchClientState()))
    private var state = WatchClientState()
    private let registry = EffectTaskRegistry<WatchClientEvent>()
    private let connectivity = WatchConnectivityAdapter()
    private var sequence: UInt64 = 0
    private var stopped = false

    public func applicationDidFinishLaunching() { send(.start) }
    public func applicationDidBecomeActive() { send(.activeChanged(true)) }
    public func applicationWillResignActive() { send(.activeChanged(false)) }
    public func send(_ event: WatchClientEvent) {
      guard !stopped else { return }
      sequence += 1
      let result = WatchClientMediator.reduce(state, event, now: Date(), sequence: sequence)
      state = result.state
      props.apply(Presenters.watch(state))
      for effect in result.effects { execute(effect) }
    }
    public func stop() {
      guard !stopped else { return }
      stopped = true
      registry.cancelAll()
      connectivity.stop()
    }
    private func execute(_ effect: WatchClientEffect) {
      switch effect.kind {
      case .cancel(let operation): registry.cancel(operation)
      case .send(let request): connectivity.send(request, operation: effect.token)
      case .observe:
        registry.start(
          effect.token,
          operation: { [connectivity] in connectivity.start(effect.token) },
          completion: { [weak self] event in self?.send(event) })
      case .deadline(let date, let requestID):
        schedule(effect.token, at: date, event: .deadline(effect.token, requestID: requestID))
      case .tick(let date): schedule(effect.token, at: date, event: .tick(effect.token))
      }
    }
    private func schedule(_ operation: OperationToken, at date: Date, event: WatchClientEvent) {
      let delay = max(0, date.timeIntervalSinceNow)
      registry.start(
        operation,
        operation: {
          do { try await Task.sleep(for: .seconds(delay)) } catch {
            return AsyncStream { $0.finish() }
          }
          return AsyncStream {
            $0.yield(event)
            $0.finish()
          }
        }, completion: { [weak self] event in self?.send(event) })
    }
  }
#endif
