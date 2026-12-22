import AppKit
import CoreImage
import KioskCore
import KioskPresentation
import KioskUI
import SwiftUI
import Testing
import Vision

@MainActor
struct WebManagementQRCardTests {
  @Test func renderedQRMatchesDisplayedIPAddressPortAndURL() async throws {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)

    var state = RootState()
    state.mode = .safeHold
    state.savedProfile = KioskProfile(
      startURL: "https://example.com", navigation: .init(rules: []),
      webAdministrationEnabled: true)
    state.webServerRunning = true
    state.webServerURL = "http://192.0.2.10:47623/"

    let connection = try #require(Presenters.root(state).standbyWebManagementConnection)
    let hosting = NSHostingView(
      rootView: WebManagementQRCard(connection: connection)
        .environment(\.locale, Locale(identifier: "en")))
    let size = NSSize(width: 400, height: 400)
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered,
      defer: false)
    window.isReleasedWhenClosed = false
    window.backgroundColor = .black
    window.contentView = hosting
    hosting.frame = NSRect(origin: .zero, size: size)
    defer { window.close() }

    let (cgImage, decodedURL) = try await waitForRenderedQR(in: hosting, window: window)
    let recognizedLines = try recognizeText(in: cgImage)
    let combinedText = recognizedLines.joined(separator: "\n")

    let parsedQR = try #require(URL(string: decodedURL))
    let qrHost = try #require(parsedQR.host(percentEncoded: false))
    let qrPort = try #require(parsedQR.port)

    #expect(decodedURL == connection.url)
    #expect(qrHost == connection.ipAddress)
    #expect(qrPort == connection.port)
    #expect(combinedText.contains(decodedURL))
    #expect(combinedText.contains("IP address"))
    #expect(combinedText.contains(qrHost))
    #expect(combinedText.contains("Port"))
    #expect(combinedText.contains(String(qrPort)))
  }

  private func waitForRenderedQR(in view: NSView, window: NSWindow) async throws -> (
    CGImage, String
  ) {
    let detector = try #require(
      CIDetector(
        ofType: CIDetectorTypeQRCode, context: nil,
        options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
    let deadline = ContinuousClock.now + .seconds(5)
    while ContinuousClock.now < deadline {
      view.layoutSubtreeIfNeeded()
      window.displayIfNeeded()
      if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
        view.cacheDisplay(in: view.bounds, to: rep)
        if let cgImage = rep.cgImage {
          let image = CIImage(cgImage: cgImage)
          if let message = detector.features(in: image)
            .compactMap({ ($0 as? CIQRCodeFeature)?.messageString })
            .first
          {
            return (cgImage, message)
          }
        }
      }
      try await Task.sleep(for: .milliseconds(20))
    }
    Issue.record("Timed out waiting for QR code to render in WebManagementQRCard")
    throw CancellationError()
  }

  private func recognizeText(in cgImage: CGImage) throws -> [String] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    request.recognitionLanguages = ["en-US"]
    let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
    try handler.perform([request])
    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
  }
}
