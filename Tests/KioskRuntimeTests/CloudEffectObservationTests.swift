import Foundation
import KioskCore
import KioskRuntime
import Testing

@MainActor
private final class ObservationWeb: WebSurfacePort {
  func create(_ token: OperationToken, mode: SurfaceDataMode, interaction: InteractionPolicy) {}
  func load(_ address: String, token: OperationToken) -> Bool { true }
  func loadHTML(_ html: String, token: OperationToken) async -> Bool { false }
  func releaseSurface() {}
  func stop() {}
}

@MainActor
private final class ObservationPresentation: PresentationPort {
  func apply(_ request: PresentationRequest) -> Bool { true }
  func release() {}
  func prepareExternalScene(_ token: OperationToken) async -> Bool { false }
  func cancelScenePreparation(_ token: OperationToken) {}
}

@MainActor
private final class ObservationDisplays: DisplayReadingPort {
  let count = 0
  let exhibitionFrame: CGRect? = nil
}

@MainActor
struct CloudEffectObservationTests {
  private func executor(
    catalog: EffectEventSource? = nil, remote: EffectEventSource? = nil
  ) -> EffectExecutor {
    let service = "ai.shiftone.plinth.tests.\(UUID())"
    return EffectExecutor(
      port: NativeEffectPort(
        web: ObservationWeb(), presentation: ObservationPresentation(),
        repository: ProfileRepository(
          fileURL: FileManager.default.temporaryDirectory.appendingPathComponent(service)),
        credentials: CredentialStore(service: service, keychain: .testDefaults),
        biometrics: BiometricCredentialAdapter(
          service: service, enableReason: { "Enable" }, unlockReason: { "Unlock" }),
        clock: FakeClock(), displays: ObservationDisplays(),
        catalogEvents: catalog, remoteEvents: remote))
  }

  @Test func rootStartsBothObservationsOnce() {
    let fixture = RuntimeFixture()
    defer { fixture.runtime.stop() }
    fixture.runtime.send(.cloudEventObservationRequested, from: .root)
    #expect(
      fixture.port.effects.map(\.kind) == [.observeCatalogCloudEvents, .observeRemoteCloudEvents])
    #expect(fixture.port.effects.map(\.token.owner) == [.cloudCatalog, .cloudRemote])
    fixture.runtime.send(.cloudEventObservationRequested, from: .root)
    #expect(fixture.port.effects.count == 2)
  }

  @Test func bothCloudAdaptersDeliverMultipleFactsInOrderThroughTheirEffectTasks() async {
    let catalog = EffectEventSource()
    let remote = EffectEventSource()
    let executor = executor(catalog: catalog, remote: remote)
    defer { executor.stop() }
    let catalogToken = OperationToken(owner: .cloudCatalog, operationID: 1)
    let remoteToken = OperationToken(owner: .cloudRemote, operationID: 1)
    let catalogFacts: [Event] = [
      .catalogCloudStatus(catalogToken, .pending), .catalogCloudStatus(catalogToken, .ready),
    ]
    let remoteFacts: [Event] = [
      .remoteDirectoryStatusChanged(remoteToken, .checking),
      .remoteDirectoryStatusChanged(remoteToken, .ready),
    ]
    var delivered: [NodeID: [Event]] = [:]
    executor.resultSink = { event, source in delivered[source, default: []].append(event) }
    for event in catalogFacts { catalog.send(event) }
    for event in remoteFacts { remote.send(event) }
    executor.execute(.init(catalogToken, .observeCatalogCloudEvents))
    executor.execute(.init(remoteToken, .observeRemoteCloudEvents))
    catalog.stop()
    remote.stop()
    await executor.registry.waitForOperation(catalogToken)
    await executor.registry.waitForOperation(remoteToken)
    #expect(delivered[.cloudCatalog] == catalogFacts)
    #expect(delivered[.cloudRemote] == remoteFacts)
    #expect(executor.registry.pendingCount == 0)
  }

  @Test func cancellationStopsTheProducerAndRejectsBufferedAndLateFacts() async {
    let remote = EffectEventSource()
    var producerStopped = false
    remote.onStop = { producerStopped = true }
    let executor = executor(remote: remote)
    defer { executor.stop() }
    let token = OperationToken(owner: .cloudRemote, operationID: 1)
    let first = Event.remoteDirectoryStatusChanged(token, .checking)
    let late = Event.remoteDirectoryStatusChanged(token, .ready)
    var delivered: [Event] = []
    var firstDelivery: CheckedContinuation<Void, Never>?
    executor.resultSink = { event, _ in
      delivered.append(event)
      let waiter = firstDelivery
      firstDelivery = nil
      waiter?.resume()
    }
    await withCheckedContinuation { continuation in
      firstDelivery = continuation
      executor.execute(.init(token, .observeRemoteCloudEvents))
      remote.send(first)
    }
    remote.send(late)
    executor.execute(.init(.init(owner: .root, operationID: 2), .cancelOperation(token)))
    remote.send(late)
    await executor.registry.waitForOperation(token)
    #expect(producerStopped)
    #expect(delivered == [first])
    #expect(executor.registry.pendingCount == 0)
  }
}
