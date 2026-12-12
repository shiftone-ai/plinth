import SwiftUI

#if os(iOS)
  import UIKit
  open class SharedURLShareController: UIViewController {
    private var root: SharedURLShareRoot?

    open override func viewDidLoad() {
      super.viewDidLoad()
      guard let extensionContext else { return }
      let root = SharedURLShareRoot(context: extensionContext)
      self.root = root
      let host = UIHostingController(
        rootView: SharedURLShareView(
          store: root.props, replace: { [weak root] in root?.replace() },
          accept: { [weak root] in root?.accept() }, cancel: { [weak root] in root?.cancel() }))
      addChild(host)
      host.view.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(host.view)
      NSLayoutConstraint.activate([
        host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
        host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        host.view.topAnchor.constraint(equalTo: view.topAnchor),
        host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      ])
      host.didMove(toParent: self)
      root.start()
    }

    open override func viewDidDisappear(_ animated: Bool) {
      super.viewDidDisappear(animated)
      root?.cancel()
    }
  }
#else
  import AppKit
  open class SharedURLShareController: NSViewController {
    private var root: SharedURLShareRoot?

    open override func loadView() { view = NSView() }

    open override func viewDidLoad() {
      super.viewDidLoad()
      guard let extensionContext else { return }
      let root = SharedURLShareRoot(context: extensionContext)
      self.root = root
      let host = NSHostingController(
        rootView: SharedURLShareView(
          store: root.props, replace: { [weak root] in root?.replace() },
          accept: { [weak root] in root?.accept() }, cancel: { [weak root] in root?.cancel() }))
      addChild(host)
      host.view.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(host.view)
      NSLayoutConstraint.activate([
        host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
        host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        host.view.topAnchor.constraint(equalTo: view.topAnchor),
        host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      ])
      preferredContentSize = NSSize(width: 520, height: 380)
      root.start()
    }

    open override func viewDidDisappear() {
      super.viewDidDisappear()
      root?.cancel()
    }
  }
#endif
