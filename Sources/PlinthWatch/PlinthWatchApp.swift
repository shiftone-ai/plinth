import KioskWatchApp
import SwiftUI

@main
struct PlinthWatch: App {
  @WKApplicationDelegateAdaptor(WatchApplication.self) private var application
  var body: some Scene {
    WindowGroup {
      WatchRootView(props: application.props.props, send: application.send)
    }
  }
}
