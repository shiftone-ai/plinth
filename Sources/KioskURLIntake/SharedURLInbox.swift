import Foundation
import KioskCore

public actor SharedURLInbox {
  public static let configurationKey = "PlinthSharedURLAppGroup"
  public static let filename = "pending-shared-url.json"
  public enum Failure: Error { case unavailable }

  private let directory: URL
  private let file: URL
  private let clock: @Sendable () -> Date

  public init(container: URL, clock: @escaping @Sendable () -> Date = { Date() }) {
    directory = container.appendingPathComponent("SharedURL", isDirectory: true)
    file = directory.appendingPathComponent(Self.filename)
    self.clock = clock
  }

  public static func applicationGroup(bundle: Bundle = .main) throws -> SharedURLInbox {
    guard let identifier = bundle.object(forInfoDictionaryKey: configurationKey) as? String,
      !identifier.isEmpty, !identifier.contains("$("),
      let container = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: identifier)
    else { throw Failure.unavailable }
    return SharedURLInbox(container: container)
  }

  public func pending() throws -> SharedURLRequest? {
    try prepareDirectory()
    return try coordinated { try current(at: $0) }
  }

  public func stage(_ request: SharedURLRequest, replacing expectedID: UUID? = nil) throws
    -> SharedURLStageResult
  {
    try Task.checkCancellation()
    try prepareDirectory()
    return try coordinated { url in
      guard request.remainingLifetime(at: clock()) > 0 else { throw SharedURLInputFailure.expired }
      if let existing = try current(at: url) {
        if existing == request { return .stored(existing) }
        guard expectedID == existing.id else { return .replacementRequired(existing) }
      }
      try Task.checkCancellation()
      let data = try JSONEncoder().encode(request)
      var options: Data.WritingOptions = [.atomic]
      #if os(iOS)
        options.insert(.completeFileProtection)
      #endif
      try data.write(to: url, options: options)
      try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
      if Task.isCancelled {
        try FileManager.default.removeItem(at: url)
        throw CancellationError()
      }
      return .stored(request)
    }
  }

  public func remove(id: UUID) throws {
    try prepareDirectory()
    try coordinated { url in
      if try current(at: url)?.id == id { try FileManager.default.removeItem(at: url) }
    }
  }

  private func prepareDirectory() throws {
    var attributes: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
    #if os(iOS)
      attributes[.protectionKey] = FileProtectionType.complete
    #endif
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: attributes)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    var directory = directory
    try directory.setResourceValues(values)
  }

  private func current(at url: URL) throws -> SharedURLRequest? {
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    let limit = SharedURLRequest.maximumURLBytes * 6 + 4096
    let data = try handle.read(upToCount: limit + 1) ?? Data()
    guard data.count <= limit,
      let request = try? JSONDecoder().decode(SharedURLRequest.self, from: data),
      request.remainingLifetime(at: clock()) > 0
    else {
      try FileManager.default.removeItem(at: url)
      return nil
    }
    return request
  }

  private func coordinated<Value>(_ operation: (URL) throws -> Value) throws -> Value {
    var coordinationError: NSError?
    var result: Result<Value, any Error>?
    let coordinator = NSFileCoordinator()
    coordinator.coordinate(writingItemAt: file, options: .forMerging, error: &coordinationError) {
      url in
      result = Result { try operation(url) }
    }
    if let coordinationError { throw coordinationError }
    guard let result else { throw Failure.unavailable }
    return try result.get()
  }
}
