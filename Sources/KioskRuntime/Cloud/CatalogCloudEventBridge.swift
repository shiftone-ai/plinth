import CloudKit
import Foundation
import KioskCore

@MainActor
public final class CatalogCloudEventBridge {
  public let source = EffectEventSource(bufferingPolicy: .unbounded)
  private var accountObserver: NSObjectProtocol?

  public init() {
    accountObserver = NotificationCenter.default.addObserver(
      forName: .CKAccountChanged, object: nil, queue: nil
    ) { [weak self] _ in
      Task { @MainActor [weak self] in self?.send(.catalogAccountAvailabilityChanged) }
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
