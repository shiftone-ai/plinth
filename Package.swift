// swift-tools-version: 6.4
import PackageDescription

let package = Package(
  name: "Plinth",
  defaultLocalization: "en",
  platforms: [.macOS(.v14), .iOS("18.4"), .watchOS(.v11)],
  products: [
    .library(name: "KioskCore", targets: ["KioskCore"]),
    .library(name: "KioskURLIntake", targets: ["KioskURLIntake"]),
    .library(name: "KioskRuntimeSupport", targets: ["KioskRuntimeSupport"]),
    .library(name: "KioskShareApp", targets: ["KioskShareApp"]),
    .library(name: "KioskPresentation", targets: ["KioskPresentation"]),
    .library(name: "KioskRuntime", targets: ["KioskRuntime"]),
    .library(name: "KioskUI", targets: ["KioskUI"]),
    .library(name: "KioskMobileApp", targets: ["KioskMobileApp"]),
    .library(name: "KioskMacApp", targets: ["KioskMacApp"]),
    .library(name: "KioskWatchApp", targets: ["KioskWatchApp"]),
    .executable(name: "Plinth", targets: ["Plinth"]),
  ],
  targets: [
    .target(name: "KioskCore"),
    .target(name: "KioskURLIntake", dependencies: ["KioskCore"]),
    .target(name: "KioskRuntimeSupport", dependencies: ["KioskCore"]),
    .target(
      name: "KioskShareApp",
      dependencies: [
        "KioskCore", "KioskPresentation", "KioskLocalization", "KioskURLIntake",
        "KioskRuntimeSupport",
      ],
      swiftSettings: [.defaultIsolation(MainActor.self)]),
    .target(name: "KioskLocalization", resources: [.process("Localizable.xcstrings")]),
    .target(name: "KioskPresentation", dependencies: ["KioskCore"]),
    .target(
      name: "KioskWatchApp",
      dependencies: [
        "KioskCore", "KioskPresentation", "KioskLocalization", "KioskRuntimeSupport",
      ], swiftSettings: [.defaultIsolation(MainActor.self)]),
    .target(
      name: "KioskRuntime",
      dependencies: [
        "KioskCore", "KioskPresentation", "KioskLocalization", "KioskRuntimeSupport",
        "KioskURLIntake",
      ],
      swiftSettings: [.defaultIsolation(MainActor.self)]),
    .target(
      name: "KioskUI",
      dependencies: [
        "KioskCore", "KioskPresentation", "KioskRuntime", "KioskLocalization",
        "KioskRuntimeSupport",
      ],
      swiftSettings: [.defaultIsolation(MainActor.self)]),
    .target(
      name: "KioskMobileApp",
      dependencies: [
        "KioskCore", "KioskPresentation", "KioskRuntime", "KioskUI", "KioskLocalization",
        "KioskRuntimeSupport",
        "KioskURLIntake",
      ],
      swiftSettings: [.defaultIsolation(MainActor.self)]),
    .target(
      name: "KioskMacApp",
      dependencies: [
        "KioskCore", "KioskPresentation", "KioskRuntime", "KioskUI", "KioskLocalization",
        "KioskURLIntake",
      ],
      swiftSettings: [.defaultIsolation(MainActor.self)]
    ),
    .testTarget(name: "KioskCoreTests", dependencies: ["KioskCore"]),
    .testTarget(name: "KioskURLIntakeTests", dependencies: ["KioskCore", "KioskURLIntake"]),
    .testTarget(name: "KioskPresentationTests", dependencies: ["KioskCore", "KioskPresentation"]),
    .testTarget(
      name: "KioskLocalizationTests",
      dependencies: ["KioskCore", "KioskPresentation", "KioskLocalization"]),
    .testTarget(
      name: "KioskRuntimeTests",
      dependencies: ["KioskCore", "KioskMacApp", "KioskRuntime", "KioskRuntimeSupport"]),
    .testTarget(
      name: "KioskAdapterTests", dependencies: ["KioskCore", "KioskMacApp", "KioskRuntime"]),
    .testTarget(
      name: "KioskNativeTests",
      dependencies: ["KioskCore", "KioskMacApp", "KioskRuntime", "KioskRuntimeSupport"],
      exclude: ["Fixtures/README.md"],
      resources: [.copy("Fixtures/video.mp4"), .copy("Fixtures/hls")]),
    .executableTarget(
      name: "Plinth", dependencies: ["KioskMacApp"],
      swiftSettings: [.defaultIsolation(MainActor.self)]
    ),
  ],
  swiftLanguageModes: [.v6]
)
