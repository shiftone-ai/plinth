#if os(iOS)
  import SwiftUI
  import UIKit

  struct MobileTextInput: UIViewRepresentable {
    let content: String
    let label: String
    let identifier: String
    var prompt: String?
    var keyboardType: UIKeyboardType = .default
    var isSecure = false
    var autofocus = false
    var submit: () -> Void = {}
    let send: (String) -> Void
    @Environment(\.isEnabled) private var enabled

    func makeCoordinator() -> Coordinator {
      Coordinator(content: content, send: send, submit: submit)
    }

    func makeUIView(context: Context) -> UITextField {
      let field = InputTextField()
      field.text = content
      field.font = .preferredFont(forTextStyle: .body)
      field.adjustsFontForContentSizeCategory = true
      field.textColor = .label
      field.autocapitalizationType = .none
      field.autocorrectionType = .no
      field.spellCheckingType = .no
      field.smartQuotesType = .no
      field.smartDashesType = .no
      field.keyboardType = keyboardType
      field.textContentType = keyboardType == .URL ? .URL : nil
      field.isSecureTextEntry = isSecure
      field.returnKeyType = .done
      field.autofocus = autofocus
      field.delegate = context.coordinator
      field.setContentHuggingPriority(.defaultLow, for: .horizontal)
      field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      field.addTarget(
        context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
      context.coordinator.viewport.observe(field)
      return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
      field.accessibilityLabel = label
      field.accessibilityIdentifier = identifier
      field.placeholder = prompt ?? label
      field.isEnabled = enabled
      context.coordinator.send = send
      context.coordinator.submit = submit
      if field.isSecureTextEntry != isSecure {
        let text = field.text
        let selection = field.selectedTextRange
        field.isSecureTextEntry = isSecure
        field.text = text
        field.selectedTextRange = selection
      }
      if let value = context.coordinator.echo.valueToRender(content, current: field.text ?? "") {
        field.text = value
      }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextField, context: Context)
      -> CGSize?
    {
      CGSize(
        width: proposal.width ?? uiView.intrinsicContentSize.width,
        height: max(44, uiView.intrinsicContentSize.height))
    }

    static func dismantleUIView(_ field: UITextField, coordinator: Coordinator) {
      field.delegate = nil
      field.removeTarget(coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
      coordinator.viewport.stop()
      coordinator.echo.clear()
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
      let echo: MobileInputEcho
      let viewport = MobileInputViewport()
      var send: (String) -> Void
      var submit: () -> Void

      init(content: String, send: @escaping (String) -> Void, submit: @escaping () -> Void) {
        echo = MobileInputEcho(content)
        self.send = send
        self.submit = submit
      }

      @objc func changed(_ field: UITextField) {
        let value = field.text ?? ""
        if echo.edited(value) { send(value) }
      }

      func textFieldDidBeginEditing(_ textField: UITextField) {
        MobileInputViewport.reveal(textField)
      }

      func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        guard textField.markedTextRange == nil else { return false }
        changed(textField)
        textField.resignFirstResponder()
        submit()
        return false
      }
    }

    private final class InputTextField: UITextField {
      var autofocus = false
      private var requestedInitialFocus = false
      override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, autofocus, !requestedInitialFocus {
          requestedInitialFocus = true
          becomeFirstResponder()
        }
      }
      override func layoutSubviews() {
        super.layoutSubviews()
        if isFirstResponder { MobileInputViewport.reveal(self) }
      }
    }
  }

  final class MobileInputViewport {
    private var observer: (any NSObjectProtocol)?
    func observe(_ view: UIView) {
      observer = NotificationCenter.default.addObserver(
        forName: UIResponder.keyboardDidShowNotification, object: nil, queue: .main
      ) { [weak view] _ in
        MainActor.assumeIsolated {
          guard let view, view.isFirstResponder else { return }
          Self.reveal(view)
        }
      }
    }
    static func reveal(_ view: UIView) {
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
    func stop() {
      if let observer { NotificationCenter.default.removeObserver(observer) }
      observer = nil
    }
  }
#endif
