import Foundation
import KioskCore
import KioskPresentation
import KioskRuntimeSupport
import KioskURLIntake
import UniformTypeIdentifiers

private enum ShareRuntimeFact: Sendable {
  case core(Event, NodeID)
  case removed(UUID, succeeded: Bool)
}

private func completed(_ fact: ShareRuntimeFact) -> AsyncStream<ShareRuntimeFact> {
  AsyncStream {
    $0.yield(fact)
    $0.finish()
  }
}

final class SharedURLShareRoot {
  let props: RenderPropsStore<SharedURLTransferProps>
  private var state = RootState()
  private let registry = EffectTaskRegistry<ShareRuntimeFact>()
  private let inbox: SharedURLInbox?
  private let context: NSExtensionContext
  private let origin = ContinuousClock.now
  private var sequence: UInt64 = 0
  private var inputOperation: OperationToken?
  private var inputProgress: Progress?
  private var closing = false
  private var pendingRemovals: Set<UUID> = []
  private var finished = false

  init(context: NSExtensionContext) {
    self.context = context
    inbox = try? SharedURLInbox.applicationGroup()
    props = RenderPropsStore(Presenters.sharedURLTransfer(state))
  }

  func start() {
    guard inputOperation == nil, !finished else { return }
    let providers = context.inputItems.compactMap { $0 as? NSExtensionItem }
      .flatMap { $0.attachments ?? [] }
      .filter { $0.hasItemConformingToTypeIdentifier(UTType.url.identifier) }
    if let failure = SharedURLRequest.inputCountFailure(providers.count) {
      send(.sharedURLInputRejected(failure), from: .platform)
      return
    }
    sequence += 1
    let token = OperationToken(owner: .platform, operationID: sequence)
    inputOperation = token
    let stream = AsyncStream<ShareRuntimeFact>.makeStream()
    inputProgress = providers[0].loadObject(ofClass: URL.self) { url, _ in
      let event: Event =
        url.map { .sharedURLInputRequested([$0.absoluteString], receivedAt: Date()) }
        ?? .sharedURLInputRejected(.invalidURL)
      stream.continuation.yield(.core(event, .platform))
      stream.continuation.finish()
    }
    registry.start(
      token, operation: { stream.stream }, completion: { [weak self] in self?.receive($0) })
  }

  func replace() { send(.sharedURLReplacementConfirmed, from: .settings) }

  func accept() {
    guard props.props.ready, !finished else { return }
    finished = true
    registry.cancelAll()
    inputProgress?.cancel()
    inputProgress = nil
    context.completeRequest(returningItems: nil)
  }

  func cancel() {
    guard !closing, !finished else { return }
    closing = true
    if let inputOperation { registry.cancel(inputOperation) }
    inputProgress?.cancel()
    inputProgress = nil
    send(.sharedURLCancelled, from: .settings)
    finishCancellationIfReady()
  }

  private var now: Double {
    let duration = origin.duration(to: .now).components
    return Double(duration.seconds) + Double(duration.attoseconds) / 1e18
  }

  private func send(_ event: Event, from source: NodeID) {
    guard !finished else { return }
    sequence += 1
    let envelope = EventEnvelope(eventID: sequence, source: source, timestamp: now, event: event)
    guard case .handled(let transition) = RootMediator.reduce(state, envelope) else { return }
    state = transition.state
    props.apply(Presenters.sharedURLTransfer(state))
    if closing {
      for effect in transition.effects {
        if case .removeSharedURL(let id) = effect.kind { pendingRemovals.insert(id) }
      }
    }
    for effect in transition.effects { execute(effect) }
  }

  private func execute(_ effect: Effect) {
    if case .cancelOperation(let cancelled) = effect.kind {
      registry.cancel(cancelled)
      return
    }
    let delay: Double
    if case .scheduleSharedURLExpiry(let deadline) = effect.kind {
      delay = max(0, deadline - now)
    } else {
      delay = 0
    }
    registry.start(
      effect.token,
      operation: { [inbox] in
        switch effect.kind {
        case .stageSharedURL(let request, let expected):
          guard let inbox else {
            return completed(.core(.sharedURLInboxFailed(effect.token), .sharedURLInbox))
          }
          do {
            let result = try await inbox.stage(request, replacing: expected)
            return completed(
              .core(
                .sharedURLInboxStaged(effect.token, result, receivedAt: Date(), metadata: nil),
                .sharedURLInbox))
          } catch { return completed(.core(.sharedURLInboxFailed(effect.token), .sharedURLInbox)) }
        case .removeSharedURL(let id):
          do {
            try await inbox?.remove(id: id)
            return completed(.removed(id, succeeded: true))
          } catch { return completed(.removed(id, succeeded: false)) }
        case .scheduleSharedURLExpiry:
          do { try await Task.sleep(for: .seconds(delay)) } catch {
            return AsyncStream { $0.finish() }
          }
          return completed(.core(.sharedURLDeadlineReached(effect.token), .idleClock))
        default: return AsyncStream { $0.finish() }
        }
      }, completion: { [weak self] in self?.receive($0) })
  }

  private func receive(_ fact: ShareRuntimeFact) {
    guard !finished else { return }
    switch fact {
    case .core(let event, let source):
      if source == .platform {
        inputProgress = nil
        guard !closing else { return }
      }
      send(event, from: source)
    case .removed(let id, let succeeded):
      pendingRemovals.remove(id)
      send(.sharedURLRemovalCompleted(id, succeeded: succeeded), from: .sharedURLInbox)
      if !succeeded {
        closing = false
      }
      finishCancellationIfReady()
    }
  }

  private func finishCancellationIfReady() {
    guard closing, pendingRemovals.isEmpty, !finished else { return }
    finished = true
    registry.cancelAll()
    context.cancelRequest(withError: CocoaError(.userCancelled))
  }
}
