import Foundation
import Testing

@testable import KioskRuntime

@MainActor
struct HTMLRequestSizeTests {
  @Test func acceptsTheHTMLLimitEvenWhenJSONEscapesEveryByte() throws {
    let body = try JSONEncoder().encode([
      "field": "itemContent", "id": UUID().uuidString,
      "value": String(repeating: "\0", count: 64 * 1024),
    ])
    let head = Data(
      "POST /api/draft/edit HTTP/1.1\r\nHost: localhost:19473\r\nContent-Length: \(body.count)\r\n\r\n"
        .utf8)
    if case .incomplete = HTTPRequest.parse(head + body.prefix(16_000)) {
      // The remaining body arrives in later reads.
    } else {
      Issue.record("Expected an incomplete request")
    }
    if case .complete(let request) = HTTPRequest.parse(head + body) {
      #expect(request.body == body)
    } else {
      Issue.record("Expected the complete escaped HTML request")
    }
  }

  @Test func rejectsADeclaredBodyBeyondTheBoundBeforeReceivingIt() {
    let head = Data(
      "POST /api/draft/edit HTTP/1.1\r\nHost: localhost:19473\r\nContent-Length: \(HTTPRequest.maximumBodyBytes + 1)\r\n\r\n"
        .utf8)
    if case .invalid = HTTPRequest.parse(head) {
      // Do not buffer an oversized body.
    } else {
      Issue.record("Expected an oversized request to be rejected")
    }
  }
}
