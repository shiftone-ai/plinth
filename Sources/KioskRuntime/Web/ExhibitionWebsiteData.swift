import KioskCore
import WebKit

@MainActor
final class ExhibitionWebsiteData {
  var current: WKWebsiteDataStore?
  private let persistentStore: @MainActor () -> WKWebsiteDataStore
  private var removalWaiters: [CheckedContinuation<Void, Never>]?

  init(persistentStore: @escaping @MainActor () -> WKWebsiteDataStore) {
    self.persistentStore = persistentStore
  }

  func store(for mode: SurfaceDataMode) async -> WKWebsiteDataStore? {
    while removalWaiters != nil {
      await withCheckedContinuation { removalWaiters?.append($0) }
    }
    guard !Task.isCancelled else { return nil }
    switch mode {
    case .newVisitorSession: return .nonPersistent()
    case .retainWebsiteData: return current ?? .nonPersistent()
    case .openPersistentStore: return persistentStore()
    case .resetPersistentStore:
      let store = persistentStore()
      removalWaiters = []
      await store.removeData(
        ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
      let waiters = removalWaiters ?? []
      removalWaiters = nil
      for waiter in waiters { waiter.resume() }
      return store
    }
  }
}
