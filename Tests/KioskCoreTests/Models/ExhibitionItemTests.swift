import Foundation
import KioskCore
import Testing

struct ExhibitionItemTests {
  @Test(arguments: ExhibitionItem.Kind.allCases)
  func supportsSingleItemDefaults(_ kind: ExhibitionItem.Kind) {
    let item = ExhibitionItem(
      kind: kind, content: kind == .html ? "<p>Welcome</p>" : "https://example.com")
    #expect(
      item.validationIssues(navigation: .init(rules: []), requiresTimedAdvance: false).isEmpty)
    #expect(item.advance == (kind == .video ? .videoEnd(maximumDuration: nil) : .stay))
  }

  @Test(arguments: [ExhibitionItem.Kind.web, .image, .html, .hls])
  func multipleNonVideoItemsRequireDuration(_ kind: ExhibitionItem.Kind) {
    var item = ExhibitionItem(
      kind: kind, content: kind == .html ? "<p>Hello</p>" : "https://example.com")
    let navigation = NavigationPolicy(rules: [])
    #expect(
      item.validationIssues(navigation: navigation, requiresTimedAdvance: true) == [
        .durationRequired
      ])
    item.advance = .after(seconds: 5)
    #expect(item.validationIssues(navigation: navigation, requiresTimedAdvance: true).isEmpty)
    item.advance = .videoEnd(maximumDuration: 5)
    #expect(
      item.validationIssues(navigation: navigation, requiresTimedAdvance: true) == [
        .unexpectedVideoEnd
      ])
  }

  @Test(arguments: [0.0, -1, Double.nan, .infinity, -.infinity])
  func rejectsInvalidDurations(_ seconds: Double) {
    for (kind, advance) in [
      (ExhibitionItem.Kind.image, ExhibitionAdvance.after(seconds: seconds)),
      (.video, .videoEnd(maximumDuration: seconds)),
    ] {
      let item = ExhibitionItem(kind: kind, content: "https://example.com/media", advance: advance)
      #expect(
        item.validationIssues(navigation: .init(rules: []), requiresTimedAdvance: true) == [
          .invalidDuration
        ])
    }
  }

  @Test func videoAlwaysAdvancesOnEndEvenWithATimeLimit() {
    var item = ExhibitionItem(kind: .video, content: "https://example.com/movie.mp4")
    item.advance = .videoEnd(maximumDuration: 10)
    #expect(item.advance.duration == 10)
    #expect(item.validationIssues(navigation: .init(rules: []), requiresTimedAdvance: true).isEmpty)
    item.advance = .stay
    #expect(
      item.validationIssues(navigation: .init(rules: []), requiresTimedAdvance: false) == [
        .videoEndRequired
      ])
    item.advance = .after(seconds: 10)
    #expect(
      item.validationIssues(navigation: .init(rules: []), requiresTimedAdvance: true) == [
        .videoEndRequired
      ])
  }

  @Test func htmlLimitCountsUTF8Bytes() {
    var item = ExhibitionItem(kind: .html, content: String(repeating: "🎨", count: 16_384))
    #expect(item.content.utf8.count == 65_536)
    #expect(
      item.validationIssues(navigation: .init(rules: []), requiresTimedAdvance: false).isEmpty)
    item.content += "a"
    #expect(
      item.validationIssues(navigation: .init(rules: []), requiresTimedAdvance: false) == [
        .htmlTooLarge
      ])
  }

  struct ReferenceCase: Sendable {
    let content: String
    let allowsHTTP: Bool
    let expected: [ExhibitionItemIssue]
  }

  @Test(arguments: [
    ReferenceCase(content: "https://media.example/photo.png", allowsHTTP: false, expected: []),
    ReferenceCase(
      content: "http://media.example/stream.m3u8", allowsHTTP: false,
      expected: [.referenceRejected(.httpDisabled)]),
    ReferenceCase(content: "http://127.0.0.1:19473/movie.mp4", allowsHTTP: true, expected: []),
    ReferenceCase(
      content: "file:///tmp/photo.png", allowsHTTP: false,
      expected: [.referenceRejected(.invalidURL)]),
    ReferenceCase(
      content: "https://user:password@example.net/", allowsHTTP: false,
      expected: [.referenceRejected(.invalidURL)]),
    ReferenceCase(
      content: "https://127.1/movie.mp4", allowsHTTP: false,
      expected: [.referenceRejected(.invalidURL)]),
    ReferenceCase(
      content: "https://example..com/image", allowsHTTP: false,
      expected: [.referenceRejected(.invalidURL)]),
    ReferenceCase(content: "  ", allowsHTTP: false, expected: [.emptyContent]),
  ])
  func appliesTheExistingURLPolicy(_ test: ReferenceCase) {
    for kind in [ExhibitionItem.Kind.web, .image, .video, .hls] {
      let item = ExhibitionItem(kind: kind, content: test.content)
      #expect(
        item.validationIssues(
          navigation: .init(rules: [], allowsHTTP: test.allowsHTTP), requiresTimedAdvance: false)
          == test.expected)
    }
  }

  @Test func explicitReferencesStillRespectDenyRules() throws {
    let origin = try #require(Origin(urlString: "https://media.example"))
    let navigation = NavigationPolicy(mode: .denylist, rules: [.init(id: 1, origin: origin)])
    let item = ExhibitionItem(kind: .image, content: "https://media.example/photo.jpg")
    #expect(
      item.validationIssues(navigation: navigation, requiresTimedAdvance: false) == [
        .referenceRejected(.urlBlocked)
      ])
  }

  @Test func navigationNeverInheritsOtherItemOrigins() {
    let policy = NavigationPolicy(rules: [])
    let first = ExhibitionItem(kind: .web, content: "https://first.example/home")
    let second = ExhibitionItem(kind: .web, content: "https://second.example/home")
    #expect(first.evaluateNavigation("https://first.example/next", policy: policy) == .allow)
    #expect(first.evaluateNavigation(second.content, policy: policy) == .cancel(.urlBlocked))
    #expect(second.evaluateNavigation(first.content, policy: policy) == .cancel(.urlBlocked))
    let image = ExhibitionItem(kind: .image, content: "https://media.example/photo.jpg")
    #expect(image.evaluateNavigation(image.content, policy: policy) == .cancel(.urlBlocked))
  }

  @Test func orderedItemsRoundTripWithIdentityAndConditionsIntact() throws {
    let items = [
      ExhibitionItem(kind: .web, content: "https://example.com", advance: .after(seconds: 12)),
      ExhibitionItem(
        kind: .image, content: "https://example.com/photo.jpg", advance: .after(seconds: 3)),
      ExhibitionItem(
        kind: .video, content: "https://example.com/movie.mp4",
        advance: .videoEnd(maximumDuration: 30)),
      ExhibitionItem(
        kind: .hls, content: "https://example.com/live.m3u8", advance: .after(seconds: 20)),
      ExhibitionItem(kind: .html, content: "<p>ありがとうございました</p>", advance: .after(seconds: 4)),
    ]
    let decoded = try JSONDecoder().decode([ExhibitionItem].self, from: JSONEncoder().encode(items))
    #expect(decoded == items)
    #expect(Set(decoded.map(\.id)).count == 5)
  }

  @Test(arguments: ["id", "kind", "content", "advance"])
  func corruptItemsDoNotAcquireDefaults(_ missingKey: String) throws {
    let item = ExhibitionItem(kind: .web, content: "https://example.com")
    var object = try #require(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(item)) as? [String: Any])
    object.removeValue(forKey: missingKey)
    let data = try JSONSerialization.data(withJSONObject: object)
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(ExhibitionItem.self, from: data)
    }
  }

  @Test(arguments: [
    #"{"kind":"future"}"#,
    #"{"kind":"after"}"#,
    #"{"kind":"after","seconds":null}"#,
    #"{"kind":"stay","seconds":10}"#,
    #"{"kind":"videoEnd","seconds":"10"}"#,
  ])
  func corruptAdvanceConditionsAreRejected(_ json: String) {
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(ExhibitionAdvance.self, from: Data(json.utf8))
    }
  }
}
