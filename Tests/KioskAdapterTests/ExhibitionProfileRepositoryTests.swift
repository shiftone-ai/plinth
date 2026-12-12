import Foundation
import KioskCore
import KioskRuntime
import Testing

struct ExhibitionProfileRepositoryTests {
  @Test func readsLegacyWithoutWritingAndCommitsTheSequenceAtTheNextRevision() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
      "plinth-sequence-\(UUID())")
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let file = directory.appendingPathComponent("profile.json")
    let legacy = legacyBytes()
    try legacy.write(to: file)
    let repository = ProfileRepository(fileURL: file)
    var migrated = try #require(try await repository.load())
    #expect(migrated.revision == 9)
    #expect(migrated.schemaVersion == 2)
    #expect(migrated.items.first?.advance == .stay)
    #expect(try Data(contentsOf: file) == legacy)
    #expect(try await repository.load()?.items == migrated.items)
    migrated.revision = 10
    migrated.items[0].advance = .after(seconds: 5)
    migrated.items.append(.init(kind: .html, content: "<p>Next</p>", advance: .after(seconds: 3)))
    try await repository.save(migrated)
    #expect(try await repository.load() == migrated)
    let committed = try Data(contentsOf: file)
    let json = try #require(JSONSerialization.jsonObject(with: committed) as? [String: Any])
    #expect(json["schemaVersion"] as? Int == 2)
    #expect(json["startURL"] == nil)
    #expect((json["items"] as? [Any])?.count == 2)
    await #expect(throws: ProfileRepository.Failure.staleRevision) {
      try await repository.save(migrated)
    }
    #expect(try Data(contentsOf: file) == committed)
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["profile.json"])
  }

  @Test(arguments: ["unknownSchema", "emptySequence", "duplicateID", "missingAdvance"])
  func invalidProfilesAreNotFilledInOrOverwritten(_ corruption: String) async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
      "plinth-sequence-invalid-\(UUID())")
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let file = directory.appendingPathComponent("profile.json")
    let original = try JSONDecoder().decode(KioskProfile.self, from: legacyBytes())
    var json = try #require(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
    switch corruption {
    case "unknownSchema": json["schemaVersion"] = 99
    case "emptySequence": json["items"] = []
    default:
      var items = try #require(json["items"] as? [[String: Any]])
      if corruption == "duplicateID" {
        items[0]["advance"] = ["kind": "after", "seconds": 5]
        items.append(items[0])
      } else {
        items[0].removeValue(forKey: "advance")
      }
      json["items"] = items
    }
    let corruptBytes = try JSONSerialization.data(withJSONObject: json)
    try corruptBytes.write(to: file)
    let repository = ProfileRepository(fileURL: file)
    await #expect(throws: ProfileRepository.Failure.corruptProfile) { try await repository.load() }
    var next = original
    next.revision += 1
    await #expect(throws: ProfileRepository.Failure.corruptProfile) {
      try await repository.save(next)
    }
    #expect(try Data(contentsOf: file) == corruptBytes)
  }

  private func legacyBytes() -> Data {
    Data(
      #"""
      {"schemaVersion":1,"revision":9,"startURL":"https://example.com/home",
       "navigation":{"mode":"allowlist","rules":[],"allowsHTTP":false},
       "interaction":{"allowsScroll":false,"allowsDrag":false},"idleTimeout":120,
       "resetMode":"newVisitorSession","recovery":{"maximumAttempts":3,"delay":2}}
      """#.utf8)
  }
}
