import Foundation
import KioskCore
import KioskRuntime
import Testing

@MainActor
private final class ControlledRemotePort: EffectPort {
  let source = EffectEventSource(bufferingPolicy: .unbounded)
  var account = "account-a"
  private let installation = RemoteInstallation(id: UUID())

  func events(for effect: Effect) async -> AsyncStream<Event> {
    guard case .observeRemoteCloudEvents = effect.kind else {
      return await singleResultEvents(for: effect)
    }
    return source.events
  }

  func perform(_ effect: Effect) async -> Event? {
    switch effect.kind {
    case .loadRemoteConfiguration: return .remoteLoaded(effect.token, installation)
    case .checkRemoteAccount:
      return .remoteAccountChecked(
        effect.token, .init(availability: .available(account), installation: installation))
    case .startRemoteDirectory(let account, _):
      source.send(.remoteDirectoryChanged(effect.token, account, [device(named: account)]))
      return nil
    default: return nil
    }
  }

  func device(named name: String) -> RemoteDevice {
    RemoteDevice(
      id: UUID(), name: name, platform: .ipad, updatedAt: Date(timeIntervalSince1970: 0))
  }

  func stop() { source.stop() }
}

@MainActor
struct RemoteCloudStreamRuntimeTests {
  private func expectNextDirectory(_ account: String, from changes: AsyncStream<String>) async {
    for await changed in changes {
      #expect(changed == account)
      return
    }
    Issue.record("The directory stream ended")
  }

  @Test(.timeLimit(.minutes(1)))
  func accountChangeRestartsTheDirectoryAndDropsTheOldSession() async throws {
    let port = ControlledRemotePort()
    let executor = EffectExecutor(port: port)
    let runtime = RootRuntime(clock: FakeClock(), executor: executor)
    defer { runtime.stop() }
    let deliver = try #require(executor.resultSink)
    let (directoryChanges, continuation) = AsyncStream.makeStream(of: String.self)
    executor.resultSink = { event, source in
      deliver(event, source)
      if case .remoteDirectoryChanged(_, let account, _) = event { continuation.yield(account) }
    }

    runtime.send(.cloudEventObservationRequested, from: .root)
    runtime.send(.remoteLoadRequested, from: .root)
    await expectNextDirectory("account-a", from: directoryChanges)
    #expect(runtime.remoteProps.props.devices.map(\.name) == ["account-a"])
    let oldSession = try #require(runtime.snapshot.root.remote.sessionOperation)

    port.account = "account-b"
    port.source.send(.remoteAccountAvailabilityChanged)
    await expectNextDirectory("account-b", from: directoryChanges)
    #expect(runtime.remoteProps.props.devices.map(\.name) == ["account-b"])

    port.source.send(
      .remoteDirectoryChanged(oldSession, "account-a", [port.device(named: "account-a")]))
    await expectNextDirectory("account-a", from: directoryChanges)
    #expect(runtime.remoteProps.props.devices.map(\.name) == ["account-b"])
  }
}
