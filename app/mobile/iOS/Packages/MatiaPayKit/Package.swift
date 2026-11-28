// swift-tools-version: 6.2
// Everything of the MatiaPay app that is not a screen: the gRPC layer and the camera/Vision work.
// Its tests run on the Mac with `swift test`, without a simulator.
import PackageDescription

let package = Package(
  name: "MatiaPayKit",
  // macOS 26: CVReadOnlyPixelBuffer (the Sendable frame carrier) starts at macOS 26 / iOS 26.
  platforms: [.iOS(.v26), .macOS(.v26)],
  products: [
    .library(name: "MatiaPayAPI", targets: ["MatiaPayAPI"]),
    .library(name: "CaptureCore", targets: ["CaptureCore"]),
    .library(name: "CaptureKit", targets: ["CaptureKit"]),
    .library(name: "CaptureFixtures", targets: ["CaptureFixtures"]),
  ],
  dependencies: [
    // The generated contracts (package name MatiaPayProto, identity = folder name "proto").
    .package(path: "../../../../proto"),
    .package(url: "https://github.com/grpc/grpc-swift-nio-transport.git", from: "2.13.3"),
  ],
  targets: [
    // The backend: one connection, the generated clients, and the two protocols the screens use.
    .target(
      name: "MatiaPayAPI",
      dependencies: [
        .product(name: "MatiaPayProto", package: "proto"),
        .product(name: "GRPCNIOTransportHTTP2TransportServices", package: "grpc-swift-nio-transport"),
      ]
    ),
    // Pure logic, no camera and no Vision: gestures, frame choice, MRZ, depth maps.
    .target(name: "CaptureCore"),
    // AVFoundation, Vision and the SwiftUI camera screen, plus the fake frame source.
    .target(name: "CaptureKit", dependencies: ["CaptureCore"]),
    // Synthetic hands and depth maps: for tests and for driving the screens in the simulator.
    .target(name: "CaptureFixtures", dependencies: ["CaptureCore"]),
    .testTarget(name: "MatiaPayAPITests", dependencies: ["MatiaPayAPI"]),
    .testTarget(name: "CaptureCoreTests", dependencies: ["CaptureCore", "CaptureFixtures"]),
    .testTarget(name: "CaptureKitTests", dependencies: ["CaptureKit", "CaptureFixtures"]),
  ],
  swiftLanguageModes: [.v6]
)
