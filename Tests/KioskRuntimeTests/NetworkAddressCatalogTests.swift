import Foundation
import Network
import Testing

@testable import KioskRuntime

@MainActor
struct NetworkAddressCatalogTests {
  @Test(arguments: [
    ("192.168.2.254", true), ("192.168.3.1", false), ("100.101.102.103", false),
    ("::ffff:192.168.2.33", true), ("::ffff:192.168.3.1", false),
    ("fe80::2", true), ("fd00:1::2", true), ("fd00:2::2", false),
    ("127.0.0.1", true), ("::1", true),
  ])
  func localScopeMatchesConnectedSubnetsAndLoopback(address: String, accepted: Bool) throws {
    let localIPv4 = try #require(IPv4Address("192.168.2.10"))
    let localIPv6 = try #require(IPv6Address("fd00:1::1"))
    let linkLocal = try #require(IPv6Address("fe80::1"))
    let ipv6Mask = Data(repeating: 255, count: 8) + Data(repeating: 0, count: 8)
    let sockaddr = Data([7, 2, 0, 0, 255, 255, 255])
    let ipv4Mask = sockaddr.withUnsafeBytes {
      NetworkAddressCatalog.netmask($0, addressOffset: 4, byteCount: 4)
    }
    let catalog = NetworkAddressCatalog(
      addresses: [],
      subnets: [
        .init(interface: "en0", address: localIPv4.rawValue, mask: ipv4Mask),
        .init(interface: "en0", address: localIPv6.rawValue, mask: ipv6Mask),
        .init(interface: "en0", address: linkLocal.rawValue, mask: ipv6Mask),
      ])
    let endpoint = NWEndpoint.hostPort(host: .init(address), port: 47623)
    #expect(catalog.accepts(remoteEndpoint: endpoint, scope: .localNetwork) == accepted)
    #expect(catalog.accepts(remoteEndpoint: endpoint, scope: .publicNetwork))
  }

  @Test func localScopeDoesNotAdvertiseRoutableAddresses() {
    let catalog = NetworkAddressCatalog(
      addresses: ["100.101.102.103", "2001:db8::1", "fd00:1::1"])
    #expect(catalog.preferredURL(port: 47623) == "http://[fd00:1::1]:47623/")
    #expect(
      catalog.preferredURL(port: 47623, scope: .publicNetwork) == "http://100.101.102.103:47623/")
    let globalOnly = NetworkAddressCatalog(addresses: ["2001:db8::1"])
    #expect(globalOnly.endpoint(port: 47623).url == nil)
    #expect(globalOnly.endpoint(port: 47623).origins.count == 1)
  }

  @Test func hostsIncludeDeviceAddressesEvenWhenTheyAreNotAdvertised() {
    let catalog = NetworkAddressCatalog(
      addresses: ["100.101.102.103", "192.168.2.1", "fe80::1"],
      preferredAddresses: ["192.168.2.1"])
    #expect(catalog.preferredURL(port: 47623, scope: .publicNetwork) == "http://192.168.2.1:47623/")
    #expect(
      catalog.hosts(port: 47623) == [
        "100.101.102.103:47623", "192.168.2.1:47623", "[fe80::1]:47623",
      ])
    #expect(catalog.endpoint(port: 47623).origins.count == 3)
  }
}
