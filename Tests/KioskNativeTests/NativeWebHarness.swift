import Foundation
import KioskCore
import KioskMacApp
import KioskRuntime
import KioskRuntimeSupport
import WebKit

@MainActor
final class NativeWebHarness: EffectExecuting {
  var resultSink: (@MainActor (Event, NodeID) -> Void)?
  let adapter: WebKitAdapter
  let events: AsyncStream<Event>
  private let continuation: AsyncStream<Event>.Continuation
  private(set) var runtime: RootRuntime!
  let controls = EffectTaskRegistry<Event>()
  private(set) var effects: [Effect] = []
  init(
    clock: any ClockPort = MonotonicClock(),
    persistentDataStore: @escaping @MainActor () -> WKWebsiteDataStore = { .nonPersistent() }
  ) {
    adapter = WebKitAdapter(persistentDataStore: persistentDataStore)
    let stream = AsyncStream<Event>.makeStream()
    events = stream.stream
    continuation = stream.continuation
    runtime = RootRuntime(clock: clock, executor: self)
    adapter.send = { [weak self] event in
      guard let self else { return nil }
      let reply = self.runtime.send(event, from: .webSurface).reply
      self.continuation.yield(event)
      return reply
    }
  }

  func execute(_ effect: Effect) {
    effects.append(effect)
    switch effect.kind {
    case .applyPresentation: resultSink?(.presentationApplied(effect.token), .platform)
    case .releasePresentation: resultSink?(.presentationReleased(effect.token), .platform)
    case .createSurface(let mode, let interaction):
      controls.start(
        effect.token,
        operation: { [adapter] in
          await adapter.create(effect.token, mode: mode, interaction: interaction)
          return AsyncStream { continuation in
            if !Task.isCancelled { continuation.yield(.surfaceCreated(effect.token)) }
            continuation.finish()
          }
        }, completion: { [weak self] event in self?.resultSink?(event, .webSurface) })
    case .releaseSurface:
      adapter.releaseSurface()
      resultSink?(.surfaceReleased(effect.token), .webSurface)
    case .load(let address):
      if !adapter.load(address, token: effect.token) {
        resultSink?(.webFailed(effect.token, .network), .webSurface)
      }
    case .loadItem(let item, _):
      controls.start(
        effect.token,
        operation: { [adapter] in
          let succeeded =
            item.kind == .html
            ? await adapter.loadHTML(item.content, token: effect.token) : false
          return AsyncStream { continuation in
            if !succeeded { continuation.yield(.webFailed(effect.token, .policyDenied)) }
            continuation.finish()
          }
        }, completion: { [weak self] event in self?.resultSink?(event, .webSurface) })
    case .cancelOperation(let token): controls.cancel(token)
    case .controlExternalWeb(let control):
      controls.start(
        effect.token,
        operation: { [adapter] in
          await adapter.control(control, token: effect.token)
          return AsyncStream { $0.finish() }
        }, completion: { _ in })
    default: break
    }
  }

  func stop() {
    controls.cancelAll()
    adapter.stop()
    resultSink = nil
    continuation.finish()
  }

  func shutdown() {
    let previous = runtime
    runtime = nil
    previous?.stop()
  }
}
