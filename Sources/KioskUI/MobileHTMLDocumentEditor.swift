#if os(iOS)
  import SwiftUI
  import UIKit

  /// Keeps UIKit's in-progress text ahead of delayed echoes from immutable render props.
  struct MobileHTMLDocumentEditor: UIViewRepresentable {
    let content: String
    let label: String
    let identifier: String
    let send: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(content: content, send: send) }

    func makeUIView(context: Context) -> UITextView {
      let view = HTMLTextView()
      view.backgroundColor = .clear
      view.textColor = .label
      view.font = .monospacedSystemFont(
        ofSize: UIFont.preferredFont(forTextStyle: .body).pointSize, weight: .regular)
      view.adjustsFontForContentSizeCategory = true
      view.autocapitalizationType = .none
      view.autocorrectionType = .no
      view.spellCheckingType = .no
      view.smartQuotesType = .no
      view.smartDashesType = .no
      view.text = content
      view.delegate = context.coordinator
      let toolbar = UIToolbar()
      toolbar.items = [
        UIBarButtonItem(systemItem: .flexibleSpace),
        UIBarButtonItem(
          systemItem: .done,
          primaryAction: UIAction { [weak view] _ in
            view?.resignFirstResponder()
          }),
      ]
      toolbar.sizeToFit()
      view.inputAccessoryView = toolbar
      context.coordinator.viewport.observe(view)
      return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
      view.accessibilityLabel = label
      view.accessibilityIdentifier = identifier
      context.coordinator.send = send
      context.coordinator.render(content, in: view)
      view.setNeedsLayout()
    }

    static func dismantleUIView(_ view: UITextView, coordinator: Coordinator) {
      view.delegate = nil
      coordinator.viewport.stop()
      coordinator.echo.clear()
    }

    final class Coordinator: NSObject, UITextViewDelegate {
      var send: (String) -> Void
      let echo: MobileInputEcho
      let viewport = MobileInputViewport()

      init(content: String, send: @escaping (String) -> Void) {
        echo = MobileInputEcho(content)
        self.send = send
      }

      func textViewDidChange(_ textView: UITextView) {
        if echo.edited(textView.text) { send(textView.text) }
      }

      func textViewDidBeginEditing(_ textView: UITextView) { MobileInputViewport.reveal(textView) }

      func render(_ content: String, in view: UITextView) {
        if let value = echo.valueToRender(content, current: view.text) { view.text = value }
      }
    }

    private final class HTMLTextView: UITextView {
      override func layoutSubviews() {
        super.layoutSubviews()
        if isFirstResponder { MobileInputViewport.reveal(self) }
      }
    }
  }
#endif
