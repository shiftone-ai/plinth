import AppKit
import KioskCore
import KioskLocalization
import KioskPresentation
import KioskRuntimeSupport
import Testing

@testable import KioskMacApp

@MainActor
struct DisplayShieldWebManagementTests {
  @Test func accessibilityChildrenExposeQRAndURLWithDistinctFrames() throws {
    var state = RootState()
    state.mode = .safeHold
    state.savedProfile = KioskProfile(
      startURL: "https://example.com", navigation: .init(rules: []),
      webAdministrationEnabled: true)
    state.webServerRunning = true
    state.webServerURL = "http://192.0.2.10:47623/"

    let store = RenderPropsStore(Presenters.root(state))
    let language = LanguagePreference(storageNamespace: "Plinth.Tests.\(UUID().uuidString)")
    language.select(.english)
    let view = DisplayShieldWebManagementView(
      rootView: DisplayShieldWebManagement(root: store, language: language))
    view.frame = NSRect(x: 0, y: 0, width: 300, height: 260)

    let children = try #require(view.accessibilityChildren() as? [NSAccessibilityElement])
    let byIdentifier = Dictionary(
      uniqueKeysWithValues: children.map { ($0.accessibilityIdentifier(), $0) })

    #expect(children.count == 2)
    let qrCode = try #require(byIdentifier["web-management-qr"])
    #expect(qrCode.accessibilityRole() == .image)
    #expect(qrCode.accessibilityLabel() == "Web management QR code")
    #expect(qrCode.accessibilityValue() as? String == "http://192.0.2.10:47623/")

    let url = try #require(byIdentifier["web-management-url"])
    #expect(url.accessibilityValue() as? String == "http://192.0.2.10:47623/")

    let qrFrame = qrCode.accessibilityFrameInParentSpace()
    let urlFrame = url.accessibilityFrameInParentSpace()
    #expect(qrFrame.width > 0)
    #expect(qrFrame.height > 0)
    #expect(urlFrame.width > 0)
    #expect(urlFrame.height > 0)
    #expect(view.bounds.contains(qrFrame))
    #expect(view.bounds.contains(urlFrame))
    #expect(qrFrame.minY >= urlFrame.maxY)

    state.webServerURL = nil
    store.apply(Presenters.root(state))
    #expect(view.accessibilityChildren()?.isEmpty == true)
  }
}
