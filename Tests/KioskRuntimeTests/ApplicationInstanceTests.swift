import Foundation
import Testing

@testable import KioskMacApp

@MainActor
struct ApplicationInstanceTests {
  @Test func onlyOneProcessCanOwnTheExhibitionAtATime() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    let first = try #require(try ApplicationInstance(lockFile: file))
    try withExtendedLifetime(first) {
      let duplicate = try ApplicationInstance(lockFile: file)
      #expect(duplicate == nil)
    }
  }
}
