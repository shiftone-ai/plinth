import KioskCore
import WebKit

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

@MainActor
final class ExhibitionWebView: WKWebView {
  init(frame: CGRect, store: WKWebsiteDataStore, interaction: InteractionPolicy) {
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = store
    configuration.preferences.isElementFullscreenEnabled = false
    configuration.mediaTypesRequiringUserActionForPlayback =
      interaction.allowsAudioAutoplay ? [] : .audio
    #if os(iOS)
      configuration.allowsInlineMediaPlayback = true
    #endif
    super.init(frame: frame, configuration: configuration)
    #if os(macOS)
      autoresizingMask = [.width, .height]
      allowsMagnification = false
    #else
      autoresizingMask = [.flexibleWidth, .flexibleHeight]
      allowsLinkPreview = false
      scrollView.isScrollEnabled = interaction.allowsScroll
      scrollView.pinchGestureRecognizer?.isEnabled = false
      scrollView.bounces = false
      scrollView.contentInsetAdjustmentBehavior = .never
      if #available(iOS 26.0, *) {
        // Exhibition content has no native bars for the system's edge effects to blend beneath.
        for edge in [
          scrollView.topEdgeEffect, scrollView.bottomEdgeEffect,
          scrollView.leftEdgeEffect, scrollView.rightEdgeEffect,
        ] {
          edge.isHidden = true
        }
      }
    #endif
    allowsBackForwardNavigationGestures = false
    isInspectable = false
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  #if os(macOS)
    override func menu(for event: NSEvent) -> NSMenu? { nil }
  #endif
}
