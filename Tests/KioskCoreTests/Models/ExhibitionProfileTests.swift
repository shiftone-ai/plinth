import Foundation
import KioskCore
import Testing

struct ExhibitionProfileTests {
  @Test(arguments: [ExhibitionItem.Kind.web, .image, .video, .hls, .html])
  func addingASecondItemEnablesAdvanceWithoutOverwritingChosenDurations(_ kind: ExhibitionItem.Kind)
    throws
  {
    let first = ExhibitionItem(kind: .web, content: "https://first.example")
    let added = ExhibitionItem(
      kind: kind, content: kind == .html ? "<p>Next</p>" : "https://next.example")
    var draft = ProfileDraft(profile: KioskProfile(items: [first], navigation: .init(rules: [])))
    #expect(draft.apply(.addItem(added)) == true)
    let saved = try #require(draft.validatedProfile)
    #expect(saved.items[0].advance == .after(seconds: 5))
    #expect(
      saved.items[1].advance
        == (kind == .video ? .videoEnd(maximumDuration: nil) : .after(seconds: 5)))
    #expect(draft.apply(.itemAdvance(first.id, .stay)) == false)
    #expect(draft.apply(.itemDurationText(first.id, "12")) == true)
    #expect(
      draft.apply(.addItem(ExhibitionItem(kind: .image, content: "https://third.example/photo")))
        == true)
    #expect(draft.validatedProfile?.items[0].advance == .after(seconds: 12))
    if kind == .video {
      #expect(draft.apply(.itemKind(added.id, .image)) == true)
      #expect(draft.validatedProfile?.items[1].advance == .after(seconds: 5))
    }
    #expect(draft.apply(.removeItem(added.id)) == true)
    #expect(draft.validatedProfile?.items[0].advance == .after(seconds: 12))
  }

  @Test func profileAndCatalogKeepEveryItemInOrder() throws {
    let original = profile()
    let encoder = JSONEncoder()
    let encoded = try encoder.encode(original)
    let decoded = try JSONDecoder().decode(KioskProfile.self, from: encoded)
    #expect(decoded == original)
    #expect(decoded.validationIssues.isEmpty)
    let json = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    #expect(json["schemaVersion"] as? Int == 2)
    #expect(json["startURL"] == nil)
    let snapshot = try #require(CatalogSnapshot(original))
    let portable = try JSONDecoder().decode(CatalogSnapshot.self, from: encoder.encode(snapshot))
    #expect(portable.items == original.items)
    #expect(portable.profile(revision: 4).items == original.items)
  }

  @Test func legacyProfileAndCatalogAcquireTheSameStableItemIdentity() throws {
    let legacy = Data(
      #"""
      {"schemaVersion":1,"revision":17,"startURL":"https://example.com/legacy",
       "navigation":{"mode":"allowlist","rules":[],"allowsHTTP":false},
       "interaction":{"allowsScroll":true,"allowsDrag":false},"idleTimeout":90,
       "resetMode":"retainWebsiteData","recovery":{"maximumAttempts":2,"delay":3}}
      """#.utf8)
    let decoder = JSONDecoder()
    let first = try decoder.decode(KioskProfile.self, from: legacy)
    let second = try decoder.decode(KioskProfile.self, from: legacy)
    #expect(first == second)
    #expect(first.schemaVersion == 2)
    #expect(first.revision == 17)
    #expect(first.items.count == 1)
    #expect(first.items.first?.kind == .web)
    #expect(first.items.first?.content == "https://example.com/legacy")
    #expect(first.items.first?.advance == .stay)
    #expect(first.validationIssues.isEmpty)
    var catalog = try #require(JSONSerialization.jsonObject(with: legacy) as? [String: Any])
    catalog.removeValue(forKey: "schemaVersion")
    catalog.removeValue(forKey: "revision")
    let snapshot = try decoder.decode(
      CatalogSnapshot.self, from: JSONSerialization.data(withJSONObject: catalog))
    #expect(snapshot.items == first.items)
  }

  @Test func cameraAndMicrophoneStayOffUntilAnAdministratorTurnsThemOn() throws {
    var json = try #require(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(profile())) as? [String: Any])
    json.removeValue(forKey: "allowsCameraAndMicrophone")
    let saved = try JSONDecoder().decode(
      KioskProfile.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(saved.allowsCameraAndMicrophone == false)
    var draft = ProfileDraft(profile: saved)
    #expect(draft.apply(.allowsCameraAndMicrophone(true)) == true)
    let local = try #require(draft.validatedProfile)
    let reloaded = try JSONDecoder().decode(KioskProfile.self, from: JSONEncoder().encode(local))
    #expect(reloaded.allowsCameraAndMicrophone)
    var remote = RemoteEditingState(targetID: UUID(), baseProfile: saved)
    #expect(remote.draft.apply(.allowsCameraAndMicrophone(true)) == true)
    #expect(remote.hasChanges)
    #expect(remote.patch.apply(to: saved)?.allowsCameraAndMicrophone == true)
  }

  @Test func audioAutoplayRequiresOptInAndSurvivesRemoteEditing() throws {
    var saved = profile()
    saved.interaction = try JSONDecoder().decode(
      InteractionPolicy.self, from: Data(#"{"allowsScroll":false,"allowsDrag":true}"#.utf8))
    #expect(!saved.interaction.allowsAudioAutoplay)
    var remote = RemoteEditingState(targetID: UUID(), baseProfile: saved)
    #expect(remote.draft.apply(.allowsAudioAutoplay(true)) == true)
    let updated = try #require(remote.patch.apply(to: saved))
    let reloaded = try JSONDecoder().decode(KioskProfile.self, from: JSONEncoder().encode(updated))
    #expect(reloaded.interaction.allowsAudioAutoplay)
  }

  @Test func returningToTheFrontStaysOnUntilAnAdministratorTurnsItOff() throws {
    var json = try #require(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(profile())) as? [String: Any])
    json.removeValue(forKey: "returnsToFront")
    let saved = try JSONDecoder().decode(
      KioskProfile.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(saved.returnsToFront)
    var draft = ProfileDraft(profile: saved)
    #expect(draft.apply(.returnsToFront(false)) == true)
    let local = try #require(draft.validatedProfile)
    let reloaded = try JSONDecoder().decode(KioskProfile.self, from: JSONEncoder().encode(local))
    #expect(reloaded.returnsToFront == false)
    var remote = RemoteEditingState(targetID: UUID(), baseProfile: saved)
    #expect(remote.draft.apply(.returnsToFront(false)) == true)
    #expect(remote.hasChanges)
    #expect(remote.patch.apply(to: saved)?.returnsToFront == false)
  }

  @Test(arguments: ["unknownSchema", "missingItems", "nullItems", "missingIdentity", "unknownKind"])
  func brokenNewProfilesNeverFallBackToTheOldURL(_ corruption: String) throws {
    var json = try #require(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(profile())) as? [String: Any])
    json["startURL"] = "https://example.com/fallback"
    switch corruption {
    case "unknownSchema": json["schemaVersion"] = 3
    case "missingItems": json.removeValue(forKey: "items")
    case "nullItems": json["items"] = NSNull()
    default:
      var items = try #require(json["items"] as? [[String: Any]])
      if corruption == "missingIdentity" { items[0].removeValue(forKey: "id") }
      if corruption == "unknownKind" { items[0]["kind"] = "future" }
      json["items"] = items
    }
    let bytes = try JSONSerialization.data(withJSONObject: json)
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(KioskProfile.self, from: bytes) }
  }

  @Test func emptyAndDuplicateSequencesCannotBeSaved() {
    var value = profile()
    value.items = []
    #expect(value.validationIssues == [.invalidSequence])
    #expect(CatalogSnapshot(value) == nil)
    value = profile()
    value.items.append(value.items[0])
    #expect(value.validationIssues == [.invalidSequence])
    #expect(CatalogSnapshot(value) == nil)
  }

  @Test func draftEditsAndReordersOnlyTheSelectedItem() throws {
    let original = profile()
    var draft = ProfileDraft(profile: original)
    let selected = original.items[2].id
    #expect(draft.apply(.itemContent(selected, "<p>Updated</p>")) == true)
    #expect(draft.apply(.itemAdvance(selected, .after(seconds: 8))) == true)
    #expect(draft.apply(.moveItem(selected, toIndex: 0)) == true)
    let saved = try #require(draft.validatedProfile)
    #expect(saved.items.map(\.id) == [selected, original.items[0].id, original.items[1].id])
    #expect(saved.items[0].content == "<p>Updated</p>")
    #expect(saved.items[0].advance == .after(seconds: 8))
    #expect(Array(saved.items.dropFirst()) == Array(original.items.dropLast()))
    #expect(original.items[2].content == "<p>Welcome</p>")
    #expect(saved.navigation == original.navigation)
    #expect(draft.apply(.moveItem(selected, toIndex: 3)) == false)
    #expect(draft.apply(.removeItem(UUID())) == false)
    #expect(draft.apply(.addItem(original.items[0])) == false)
  }

  @Test func deletingTheLastItemLeavesAnInvalidDraftUntilAnotherIsAdded() {
    var draft = ProfileDraft(profile: profile())
    let ids = draft.profile.items.map(\.id)
    for id in ids { #expect(draft.apply(.removeItem(id)) == true) }
    #expect(draft.profile.items.isEmpty)
    #expect(draft.validatedProfile == nil)
    let item = ExhibitionItem(kind: .image, content: "https://media.example/photo.png")
    #expect(draft.apply(.addItem(item)) == true)
    #expect(draft.validatedProfile?.items == [item])
  }

  @Test func oneURLChangesRequireAnExistingWebItemAndPreserveTheRest() throws {
    let original = profile()
    let webID = original.items[0].id
    var changed = original
    #expect(changed.replaceWebURL("https://updated.example", itemID: webID) == true)
    #expect(changed.items[0].content == "https://updated.example")
    #expect(Array(changed.items.dropFirst()) == Array(original.items.dropFirst()))
    #expect(changed.replaceWebURL("https://wrong.example", itemID: original.items[1].id) == false)
    #expect(changed.replaceWebURL("https://wrong.example", itemID: UUID()) == false)
    let patch = RemoteProfilePatch(
      baseRevision: original.revision,
      edits: [.webURL(itemID: webID, value: "https://updated.example")])
    let remote = try #require(patch.apply(to: original))
    #expect(remote.items == changed.items)
    #expect(remote.revision == original.revision + 1)
    let ambiguous = RemoteProfilePatch(
      baseRevision: original.revision, edits: [.startURL("https://wrong.example")])
    #expect(ambiguous.apply(to: original) == nil)
    var draft = ProfileDraft(profile: original)
    #expect(draft.apply(.startURL("https://wrong.example")) == false)
    #expect(draft.profile == original)
  }

  @Test func remoteEditorCarriesTheWholeSequenceWithoutChangingOtherSettings() throws {
    let original = profile()
    var editor = RemoteEditingState(targetID: UUID(), baseProfile: original)
    let id = original.items[2].id
    #expect(editor.draft.apply(.moveItem(id, toIndex: 0)) == true)
    #expect(editor.hasChanges)
    let result = try #require(editor.patch.apply(to: original))
    #expect(result.items == editor.draft.profile.items)
    #expect(result.navigation == original.navigation)
    #expect(result.interaction == original.interaction)
    #expect(result.recovery == original.recovery)
    #expect(result.webAdministrationEnabled == original.webAdministrationEnabled)
  }

  private func profile() -> KioskProfile {
    KioskProfile(
      items: [
        .init(kind: .web, content: "https://example.com", advance: .after(seconds: 5)),
        .init(kind: .video, content: "https://media.example/movie.mp4"),
        .init(kind: .html, content: "<p>Welcome</p>", advance: .after(seconds: 3)),
      ], navigation: .init(rules: []))
  }

  @Test func invalidDurationTextRemainsEditableAndEncodableUntilItIsFixed() throws {
    let original = profile()
    var draft = ProfileDraft(profile: original)
    let id = original.items[0].id
    #expect(draft.apply(.itemDurationText(id, "not a number")) == true)
    #expect(draft.validatedProfile == nil)
    #expect(draft.validationIssues(for: id) == [.invalidDuration])
    #expect(draft.profile.items == original.items)
    #expect(throws: Never.self) { try JSONEncoder().encode(draft) }
    #expect(draft.apply(.itemDurationText(id, "2.5")) == true)
    #expect(draft.validatedProfile?.items[0].advance == .after(seconds: 2.5))
    #expect(draft.validatedProfile?.items[1] == original.items[1])
  }
}
