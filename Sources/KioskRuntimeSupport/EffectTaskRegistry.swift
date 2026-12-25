import Foundation
import KioskCore

@MainActor
public final class EffectTaskRegistry<Output: Sendable> {
  private struct Record {
    let token: OperationToken
    let task: Task<Void, Never>
    var valid: Bool
  }
  private var records: [UUID: Record] = [:]
  public var pendingCount: Int { records.count }
  public init() {}

  public func start(
    _ token: OperationToken, operation: @escaping @MainActor () async -> AsyncStream<Output>,
    completion: @escaping @MainActor (Output) -> Void
  ) {
    let id = UUID()
    let task = Task { [weak self] in
      guard self?.records[id]?.valid == true, !Task.isCancelled else {
        self?.records.removeValue(forKey: id)
        return
      }
      let events = await operation()
      for await event in events {
        guard let self else { break }
        guard records[id]?.valid == true, !Task.isCancelled else { continue }
        completion(event)
      }
      self?.records.removeValue(forKey: id)
    }
    records[id] = Record(token: token, task: task, valid: true)
  }

  public func cancel(_ token: OperationToken) {
    let ids = records.filter { $0.value.token == token }.map(\.key)
    for id in ids {
      guard var record = records[id] else { continue }
      record.valid = false
      records[id] = record
      record.task.cancel()
    }
  }

  public func cancelAll() {
    let tokens = Set(records.values.map(\.token))
    for token in tokens { cancel(token) }
  }

  public func waitForOperation(_ token: OperationToken) async {
    let tasks = records.values.filter { $0.token == token }.map(\.task)
    for task in tasks { await task.value }
  }
}
