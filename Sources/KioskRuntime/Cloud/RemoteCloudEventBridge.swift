import CloudKit
import KioskCore

@MainActor
public final class RemoteCloudEventBridge {
  public static let bufferedEventLimit = 64
  public let source = EffectEventSource(
    bufferingPolicy: .bufferingNewest(bufferedEventLimit))
  private var accountObserver: NSObjectProtocol?

  public init() {
    accountObserver = NotificationCenter.default.addObserver(
      forName: .CKAccountChanged, object: nil, queue: nil
    ) { [weak self] _ in
      Task { @MainActor [weak self] in self?.send(.remoteAccountAvailabilityChanged) }
    }
    source.onTermination = { [weak self] _ in self?.removeAccountObserver() }
  }

  isolated deinit {
    if let accountObserver { NotificationCenter.default.removeObserver(accountObserver) }
  }

  public func send(_ event: Event) {
    source.send(event)
  }

  private func removeAccountObserver() {
    if let accountObserver { NotificationCenter.default.removeObserver(accountObserver) }
    accountObserver = nil
  }
}
