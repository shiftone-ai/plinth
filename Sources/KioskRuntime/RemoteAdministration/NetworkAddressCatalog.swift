import Darwin
import Foundation
import KioskCore
import Network

struct NetworkAddressCatalog {
  struct Subnet {
    let interface: String
    let address: Data
    let mask: Data

    func contains(_ peer: any IPAddress) -> Bool {
      let bytes = peer.rawValue
      guard bytes.count == address.count, mask.count == address.count,
        mask.contains(where: { $0 != 0 })
      else { return false }
      if peer.isLinkLocal, let scope = peer.interface, scope.name != interface {
        return false
      }
      return zip(zip(address, bytes), mask).allSatisfy { pair, maskByte in
        (pair.0 & maskByte) == (pair.1 & maskByte)
      }
    }
  }

  private struct AddressEntry {
    let name: String
    let address: String
    let ipv6: Bool
  }

  private let addresses: [String]
  private let preferredAddresses: [String]
  private let subnets: [Subnet]

  init(addresses: [String], preferredAddresses: [String]? = nil, subnets: [Subnet] = []) {
    self.addresses = addresses
    self.preferredAddresses = preferredAddresses ?? addresses
    self.subnets = subnets
  }

  init(path: NWPath?) {
    let selectedInterfaces = path?.availableInterfaces.filter {
      path?.usesInterfaceType($0.type) == true
    }
    let selectedNames = selectedInterfaces.map { Set($0.map(\.name)) }
    var entries: [AddressEntry] = []
    var connectedSubnets: [Subnet] = []
    var first: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&first) == 0 else {
      addresses = ["127.0.0.1", "::1"]
      preferredAddresses = []
      subnets = []
      return
    }
    defer { freeifaddrs(first) }
    var current = first
    while let entry = current?.pointee {
      defer { current = entry.ifa_next }
      guard let socketAddress = entry.ifa_addr,
        entry.ifa_flags & UInt32(IFF_UP) != 0,
        socketAddress.pointee.sa_family == AF_INET || socketAddress.pointee.sa_family == AF_INET6
      else { continue }
      let name = String(cString: entry.ifa_name)
      guard let address = Self.numericAddress(socketAddress) else { continue }
      if let mask = entry.ifa_netmask,
        let subnet = Self.subnet(address: address, mask: mask, interface: name)
      {
        connectedSubnets.append(subnet)
      }
      guard address != "127.0.0.1", address != "::1" else {
        continue
      }
      entries.append(
        AddressEntry(
          name: name, address: address, ipv6: socketAddress.pointee.sa_family == AF_INET6))
    }
    // Prefer IPv4 when both families are usable. IPv6-only networks retain their IPv6 URL.
    entries.sort {
      if $0.ipv6 != $1.ipv6 { return !$0.ipv6 }
      return $0.name == $1.name ? $0.address < $1.address : $0.name < $1.name
    }
    addresses =
      Set(entries.map { String($0.address.prefix(while: { $0 != "%" })) }).sorted()
      + ["127.0.0.1", "::1"]
    preferredAddresses = entries.filter {
      selectedNames?.contains($0.name) != false && !$0.address.contains("%")
    }.map(\.address)
    subnets = connectedSubnets
  }

  private static func numericAddress(_ socketAddress: UnsafePointer<sockaddr>) -> String? {
    var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
    guard
      getnameinfo(
        socketAddress, socklen_t(socketAddress.pointee.sa_len), &buffer,
        socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0
    else { return nil }
    return String(bytes: buffer.prefix(while: { $0 != 0 }).map(UInt8.init), encoding: .utf8)
  }

  private static func subnet(
    address: String, mask: UnsafePointer<sockaddr>, interface: String
  ) -> Subnet? {
    let rawMask = UnsafeRawBufferPointer(start: mask, count: Int(mask.pointee.sa_len))
    if let ipv4 = IPv4Address(address),
      let offset = MemoryLayout<sockaddr_in>.offset(of: \.sin_addr)
    {
      let bytes = netmask(rawMask, addressOffset: offset, byteCount: ipv4.rawValue.count)
      return Subnet(interface: interface, address: ipv4.rawValue, mask: bytes)
    }
    let host = String(address.prefix(while: { $0 != "%" }))
    if let ipv6 = IPv6Address(host),
      let offset = MemoryLayout<sockaddr_in6>.offset(of: \.sin6_addr)
    {
      let bytes = netmask(rawMask, addressOffset: offset, byteCount: ipv6.rawValue.count)
      return Subnet(interface: interface, address: ipv6.rawValue, mask: bytes)
    }
    return nil
  }

  static func netmask(
    _ buffer: UnsafeRawBufferPointer, addressOffset offset: Int, byteCount: Int
  ) -> Data {
    let bytes = buffer.dropFirst(offset).prefix(byteCount)
    // Darwin is allowed to omit trailing zero bytes from a netmask sockaddr.
    return Data(bytes) + Data(repeating: 0, count: byteCount - bytes.count)
  }

  func accepts(remoteEndpoint: NWEndpoint, scope: WebAdministrationScope) -> Bool {
    if scope == .publicNetwork { return true }
    guard case .hostPort(let host, _) = remoteEndpoint else { return false }
    let peer: any IPAddress
    switch host {
    case .ipv4(let ipv4): peer = ipv4
    case .ipv6(let ipv6): peer = ipv6.asIPv4.map { $0 as any IPAddress } ?? ipv6
    default: return false
    }
    return peer.isLoopback || subnets.contains { $0.contains(peer) }
  }

  func hosts(port: UInt16) -> Set<String> {
    Set(
      addresses.map { address in
        address.contains(":") ? "[\(address)]:\(port)" : "\(address):\(port)"
      })
  }

  func preferredURL(port: UInt16, scope: WebAdministrationScope = .localNetwork) -> String? {
    guard
      let address = preferredAddresses.first(where: {
        $0 != "127.0.0.1" && $0 != "::1" && (scope == .publicNetwork || Self.isLocalAddress($0))
      })
    else { return nil }
    let host = address.contains(":") ? "[\(address)]" : address
    return "http://\(host):\(port)/"
  }

  func endpoint(port: UInt16, scope: WebAdministrationScope = .localNetwork) -> WebServerEndpoint {
    WebServerEndpoint(
      url: preferredURL(port: port, scope: scope),
      origins: addresses.compactMap { address in
        let host = address.contains(":") ? "[\(address)]" : address
        return Origin(urlString: "http://\(host):\(port)/")
      })
  }

  private static func isLocalAddress(_ address: String) -> Bool {
    if let ipv4 = IPv4Address(address) {
      let bytes = ipv4.rawValue
      return ipv4.isLinkLocal || bytes[0] == 10
        || (bytes[0] == 172 && (16...31).contains(bytes[1]))
        || (bytes[0] == 192 && bytes[1] == 168)
    }
    return IPv6Address(address)?.isUniqueLocal == true
  }
}
