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
      context.coordinator.observeKeyboard(for: view)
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
      coordinator.stopObservingKeyboard()
    }

    final class Coordinator: NSObject, UITextViewDelegate {
      var send: (String) -> Void
      private var rendered: String
      private var pending: [String] = []
      private var keyboardObserver: (any NSObjectProtocol)?

      init(content: String, send: @escaping (String) -> Void) {
        rendered = content
        self.send = send
      }

      func textViewDidChange(_ textView: UITextView) {
        pending.append(textView.text)
        send(textView.text)
      }

      func textViewDidBeginEditing(_ textView: UITextView) { Self.reveal(textView) }

      func observeKeyboard(for view: UITextView) {
        keyboardObserver = NotificationCenter.default.addObserver(
          forName: UIResponder.keyboardDidShowNotification, object: nil, queue: .main
        ) { [weak view] _ in
          MainActor.assumeIsolated {
            guard let view, view.isFirstResponder else { return }
            Self.reveal(view)
          }
        }
      }

      static func reveal(_ view: UITextView) {
        var ancestor = view.superview
        while let parent = ancestor {
          if let scroll = parent as? UIScrollView {
            let rect = view.convert(view.bounds, to: scroll)
            if !scroll.bounds.inset(by: scroll.adjustedContentInset).contains(rect) {
              scroll.scrollRectToVisible(rect, animated: false)
            }
          }
          ancestor = parent.superview
        }
      }

      func stopObservingKeyboard() {
        if let keyboardObserver { NotificationCenter.default.removeObserver(keyboardObserver) }
        keyboardObserver = nil
      }

      func render(_ content: String, in view: UITextView) {
        if let echo = pending.lastIndex(of: content) {
          pending.removeFirst(echo + 1)
          rendered = content
          if !pending.isEmpty { return }
        } else {
          guard content != rendered else { return }
          rendered = content
          pending.removeAll()
        }
        if view.text != content { view.text = content }
      }
    }

    private final class HTMLTextView: UITextView {
      override func layoutSubviews() {
        super.layoutSubviews()
        if isFirstResponder { Coordinator.reveal(self) }
      }
    }
  }
#endif
