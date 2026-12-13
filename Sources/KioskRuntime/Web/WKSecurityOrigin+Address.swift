import WebKit

extension WKSecurityOrigin {
  var address: String {
    port == 0 ? "\(self.protocol)://\(host)" : "\(self.protocol)://\(host):\(port)"
  }
}
