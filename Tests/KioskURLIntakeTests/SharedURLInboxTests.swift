import Foundation
import KioskCore
import KioskURLIntake
import Testing
import os

struct SharedURLInboxTests {
  @Test func concurrentWritersRequireConfirmationRatherThanOverwriting() async throws {
    let container = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: container) }
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let first = try SharedURLRequest(urls: ["https://example.com/first"], at: date)
    let second = try SharedURLRequest(urls: ["https://example.com/second"], at: date)
    let firstInbox = SharedURLInbox(container: container, clock: { date })
    let secondInbox = SharedURLInbox(container: container, clock: { date })
    async let firstWrite = firstInbox.stage(first)
    async let secondWrite = secondInbox.stage(second)
    let pair = try await (firstWrite, secondWrite)
    let results = [pair.0, pair.1]
    let winners = results.compactMap { result -> SharedURLRequest? in
      if case .stored(let request) = result { return request }
      return nil
    }
    #expect(winners.count == 1)
    let winner = try #require(winners.first)
    #expect(results.contains(.replacementRequired(winner)))
    #expect(try await firstInbox.pending() == winner)
  }

  @Test func requiresConfirmationToReplaceAndDoesNotDeleteANewerRequest() async throws {
    let container = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: container) }
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let first = try SharedURLRequest(urls: ["https://example.com/first"], at: now)
    let second = try SharedURLRequest(urls: ["https://example.com/second"], at: now)
    let third = try SharedURLRequest(urls: ["https://example.com/third"], at: now)
    let sender = SharedURLInbox(container: container, clock: { now })
    let receiver = SharedURLInbox(container: container, clock: { now })
    #expect(try await sender.stage(first) == .stored(first))
    #expect(try await receiver.pending() == first)
    #expect(try await sender.stage(second) == .replacementRequired(first))
    #expect(try await receiver.pending() == first)
    #expect(try await sender.stage(second, replacing: first.id) == .stored(second))
    #expect(try await sender.stage(third, replacing: first.id) == .replacementRequired(second))
    try await receiver.remove(id: first.id)
    #expect(try await receiver.pending() == second)
    try await receiver.remove(id: second.id)
    #expect(try await sender.pending() == nil)
    let directory = container.appendingPathComponent("SharedURL")
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
  }

  @Test func expiresAndPurgesTheProtectedFileWithoutKeepingHistory() async throws {
    let container = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: container) }
    let clock = OSAllocatedUnfairLock(initialState: Date(timeIntervalSince1970: 1_700_000_000))
    let now = clock.withLock { $0 }
    let inbox = SharedURLInbox(container: container, clock: { clock.withLock { $0 } })
    let request = try SharedURLRequest(urls: ["https://example.com/shared"], at: now)
    #expect(try await inbox.stage(request) == .stored(request))
    let file = container.appendingPathComponent("SharedURL/" + SharedURLInbox.filename)
    let permissions =
      try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
    #expect(permissions?.intValue == 0o600)
    clock.withLock { $0 = $0.addingTimeInterval(300) }
    #expect(try await inbox.pending() == nil)
    #expect(!FileManager.default.fileExists(atPath: file.path))
    await #expect(throws: SharedURLInputFailure.expired) { try await inbox.stage(request) }
  }

  @Test func aBrokenPendingRecordIsRemovedRatherThanFilledIn() async throws {
    let container = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: container) }
    let inbox = SharedURLInbox(container: container)
    #expect(try await inbox.pending() == nil)
    let file = container.appendingPathComponent("SharedURL/" + SharedURLInbox.filename)
    try Data("{\"url\":\"https://example.com\"}".utf8).write(to: file)
    #expect(try await inbox.pending() == nil)
    #expect(!FileManager.default.fileExists(atPath: file.path))
  }
}
