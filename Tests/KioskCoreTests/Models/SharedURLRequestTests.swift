import Foundation
import KioskCore
import Testing

struct SharedURLRequestTests {
  @Test func preservesTheURLAndExpiresAfterFiveMinutes() throws {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let url = "https://example.com/path?access=fixture#section"
    let request = try SharedURLRequest(urls: [url], at: now)
    #expect(request.url == url)
    #expect(request.remainingLifetime(at: now.addingTimeInterval(299)) == 1)
    #expect(request.remainingLifetime(at: now.addingTimeInterval(300)) == 0)
    #expect(request.remainingLifetime(at: now.addingTimeInterval(-1)) == 0)
    #expect(
      try JSONDecoder().decode(SharedURLRequest.self, from: JSONEncoder().encode(request))
        == request)
  }

  @Test(arguments: [
    ([] as [String], SharedURLInputFailure.missingURL),
    (["https://example.com", "https://example.net"], .multipleURLs),
    (["file:///example.html"], .invalidURL),
    (["javascript:alert(1)"], .invalidURL),
    (["https://user:password@example.net"], .invalidURL),
    (
      ["https://example.com/" + String(repeating: "a", count: SharedURLRequest.maximumURLBytes)],
      .tooLong
    ),
  ])
  func rejectsMissingMultipleOrUnsupportedInputs(_ urls: [String], _ failure: SharedURLInputFailure)
  {
    #expect(throws: failure) { try SharedURLRequest(urls: urls, at: Date()) }
  }

  @Test func doesNotFillMissingIdentityOrAcceptAnExtendedLifetime() throws {
    let request = try SharedURLRequest(
      urls: ["http://example.com"], at: Date(timeIntervalSinceReferenceDate: 10))
    let original = try #require(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
    for key in ["id", "receivedAt", "expiresAt", "version"] {
      var invalid = original
      invalid.removeValue(forKey: key)
      let data = try JSONSerialization.data(withJSONObject: invalid)
      #expect(throws: (any Error).self) {
        try JSONDecoder().decode(SharedURLRequest.self, from: data)
      }
    }
    for (key, value) in [("version", 2), ("expiresAt", 311)] {
      var invalid = original
      invalid[key] = value
      let data = try JSONSerialization.data(withJSONObject: invalid)
      #expect(throws: SharedURLInputFailure.invalidRecord) {
        try JSONDecoder().decode(SharedURLRequest.self, from: data)
      }
    }
  }
}
