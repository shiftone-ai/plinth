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
      ("http://192.0.2.10:47623/", "en", "Web management"),
      ("http://192.0.2.10:47623/", "ja", "Webからの管理"),
      ("http://[2001:db8::10]:47624/", "en", "Web management"),
    ]
  )
  func renderedQRMatchesSingleDisplayedURLLine(
    urlString: String, localeIdentifier: String, expectedTitle: String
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

    #expect(decodedURL == connection.url)
    try #require(lines.count == 2)
    #expect(
      lines[0].replacingOccurrences(of: " ", with: "")
        == expectedTitle.replacingOccurrences(of: " ", with: ""))
    #expect(lines[1] == decodedURL)
  }
}
