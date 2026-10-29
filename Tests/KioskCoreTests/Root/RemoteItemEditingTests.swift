import Foundation
import KioskCore
import Testing

struct RemoteItemEditingTests {
  @Test func itemControlsUpdateOnlyTheRemoteDraftAndRetainSaveValidation() throws {
    let web = ExhibitionItem(
      kind: .web, content: "https://example.com/home", advance: .after(seconds: 5))
    let image = ExhibitionItem(
      kind: .image, content: "https://example.com/media", advance: .after(seconds: 8))
    let html = ExhibitionItem(
      kind: .html, content: "<p>Ready</p>", advance: .after(seconds: 9))
    let discarded = ExhibitionItem(
      kind: .image, content: "https://example.com/discarded", advance: .after(seconds: 6))
    let original = KioskProfile(items: [web, image], navigation: .init(rules: []))
    let local = try fixtureProfile(startURL: "https://example.com/controller")
    let target = UUID()
    var state = RootState()
    state.mode = .administration
    state.administratorSession = true
    state.savedProfile = local
    state.remote.selectedDeviceID = target
    state.remote.editing = .init(targetID: target, baseProfile: original)
    let edits: [ProfileDraftEdit] = [
      .itemContent(web.id, "https://example.com/next"), .itemKind(image.id, .video),
      .itemAdvance(image.id, .videoEnd(maximumDuration: 12)),
      .itemDurationText(web.id, "15"), .addItem(html), .addItem(discarded),
      .moveItem(html.id, toIndex: 0), .removeItem(discarded.id),
    ]
    for edit in edits {
      let updated = try transition(state, edit)
      try #require(updated.reply == .accepted)
      state = updated.state
    }
    let editing = try #require(state.remote.editing)
    let saved = try #require(editing.patch.apply(to: original))
    #expect(saved.items.map(\.id) == [html.id, web.id, image.id])
    #expect(saved.items.map(\.kind) == [.html, .web, .video])
    #expect(saved.items[0] == html)
    #expect(saved.items[1].content == "https://example.com/next")
    #expect(saved.items[1].advance == .after(seconds: 15))
    #expect(saved.items[2].advance == .videoEnd(maximumDuration: 12))
    #expect(saved.navigation == original.navigation)
    #expect(state.savedProfile == local)
    let invalid = try transition(state, .itemDurationText(html.id, "-1"))
    #expect(invalid.reply == .accepted)
    #expect(invalid.state.remote.editing?.draft.itemDurationTexts[html.id.uuidString] == "-1")
    #expect(invalid.state.remote.editing?.patch.edits.isEmpty == true)
    for edit in [ProfileDraftEdit.webAdministrationEnabled(true), .itemContent(UUID(), "other")] {
      let rejected = try transition(state, edit)
      #expect(rejected.reply == .rejected(.invalidState))
      #expect(rejected.state == state)
    }
    let wrongSource = try transition(
      state, .itemContent(web.id, "other"), source: .webAdministration)
    #expect(wrongSource.reply == .rejected(.invalidState))
    #expect(wrongSource.state == state)
  }

  private func transition(_ state: RootState, _ edit: ProfileDraftEdit, source: NodeID = .settings)
    throws -> Transition<RootState>
  {
    try #require(
      handled(RootMediator.reduce(state, envelope(.remoteEditDraftChanged(edit), source: source))))
  }
}
