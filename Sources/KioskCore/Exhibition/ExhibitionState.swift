public enum ExhibitionPhase: String, Codable, Sendable {
  case inactive, preparing, ready, quiescing, recreatingSurface, loadingHome, recovering,
    unavailable
}

public enum PageLoadPhase: String, Sendable { case loading, settled }

public struct ItemPreload: Equatable, Sendable {
  public let operation: OperationToken
  public let item: ExhibitionItem
}

public struct ExhibitionState: Equatable, Sendable {
  public var epoch: UInt64 = 1
  public var phase: ExhibitionPhase = .inactive
  public var pageLoad: PageLoadPhase = .settled
  public var profile: KioskProfile?
  public var generation: UInt64 = 0
  public var operation: OperationToken?
  public var releaseOperation: OperationToken?
  public var idleOperation: OperationToken?
  public var retryOperation: OperationToken?
  public var idleDeadline: Double?
  public var retryDeadline: Double?
  public var retryDue = false
  public var retryAttempt = 0
  public var surfaceExists = false
  public var stopping = false
  public var resetMode: ResetMode = .newVisitorSession
  public var currentURL: String?
  public var currentItemIndex = 0
  public var lap: UInt64 = 0
  public var itemOperation: OperationToken?
  public var itemDeadline: Double?
  public var itemLoadOperation: OperationToken?
  public var itemLoadDeadline: Double?
  public var preload: ItemPreload?
  public var failedItems: Set<ExhibitionItem.ID> = []
  public var localWebServerOrigins: [Origin] = []
  public var currentItem: ExhibitionItem? {
    guard let items = profile?.items, items.indices.contains(currentItemIndex) else { return nil }
    return items[currentItemIndex]
  }
  public var inputAvailable: Bool { phase == .ready && currentItem?.kind == .web }
  public init() {}
}
