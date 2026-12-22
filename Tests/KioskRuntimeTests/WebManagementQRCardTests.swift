import CoreGraphics
import CoreImage
import KioskCore
import KioskPresentation
import KioskUI
import PDFKit
import SwiftUI
import Testing

@MainActor
struct WebManagementQRCardTests {
  @Test(
    arguments: [
      ("http://192.0.2.10:47623/", "en", "IP address", "Port"),
      ("http://192.0.2.10:47623/", "ja", "IPアドレス", "ポート"),
      ("http://[2001:db8::10]:47624/", "en", "IP address", "Port"),
    ]
  )
  func renderedQRMatchesDisplayedIPAddressPortAndURL(
    urlString: String, localeIdentifier: String, ipLabel: String, portLabel: String
  ) throws {
    var state = RootState()
    state.mode = .safeHold
    state.savedProfile = KioskProfile(
      startURL: "https://example.com", navigation: .init(rules: []),
      webAdministrationEnabled: true)
    state.webServerRunning = true
    state.webServerURL = urlString

    let connection = try #require(Presenters.root(state).standbyWebManagementConnection)
    let renderer = ImageRenderer(
      content: WebManagementQRCard(connection: connection)
        .environment(\.locale, Locale(identifier: localeIdentifier)))
    renderer.scale = 2

    let cgImage = try #require(renderer.cgImage)
    let context = CIContext(options: [.useSoftwareRenderer: true])
    let detector = try #require(
      CIDetector(
        ofType: CIDetectorTypeQRCode, context: context,
        options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
    let qrMessages = detector.features(in: CIImage(cgImage: cgImage))
      .compactMap { ($0 as? CIQRCodeFeature)?.messageString }
    let decodedURL = try #require(qrMessages.first)

    let pdfData = NSMutableData()
    renderer.render { size, render in
      var box = CGRect(origin: .zero, size: size)
      guard let consumer = CGDataConsumer(data: pdfData as CFMutableData),
        let pdfContext = CGContext(consumer: consumer, mediaBox: &box, nil)
      else { return }
      pdfContext.beginPDFPage(nil)
      render(pdfContext)
      pdfContext.endPDFPage()
      pdfContext.closePDF()
    }
    let pdfDocument = try #require(PDFDocument(data: pdfData as Data))
    let lines = try #require(pdfDocument.string)
      .split(whereSeparator: \.isNewline)
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }

    let parsedQR = try #require(URL(string: decodedURL))
    let qrHost = try #require(parsedQR.host(percentEncoded: false))
    let qrPort = try #require(parsedQR.port)

    let normalizedLines = lines.map { $0.replacingOccurrences(of: " ", with: "") }
    let expectedIPLine = "\(ipLabel)\(qrHost)".replacingOccurrences(of: " ", with: "")
    let expectedPortLine = "\(portLabel)\(qrPort)".replacingOccurrences(of: " ", with: "")

    #expect(decodedURL == connection.url)
    #expect(qrHost == connection.ipAddress)
    #expect(qrPort == connection.port)
    #expect(normalizedLines.contains(expectedIPLine))
    #expect(normalizedLines.contains(expectedPortLine))
    #expect(lines.contains(decodedURL))
  }
}
