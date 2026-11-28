// swift-tools-version: 6.0
// The generated Swift contracts as a local package: in Xcode, add app/proto as a local
// package and `import MatiaPayProto`. Runtime versions match the Buf plugins in buf.gen.swift.yaml.
import PackageDescription

let package = Package(
  name: "MatiaPayProto",
  platforms: [.iOS(.v18), .macOS(.v15)],
  products: [
    .library(name: "MatiaPayProto", targets: ["MatiaPayProto"])
  ],
  dependencies: [
    .package(url: "https://github.com/apple/swift-protobuf.git", exact: "1.41.0"),
    .package(url: "https://github.com/grpc/grpc-swift-protobuf.git", exact: "2.5.0"),
    .package(url: "https://github.com/grpc/grpc-swift-2.git", from: "2.4.4"),
  ],
  targets: [
    .target(
      name: "MatiaPayProto",
      dependencies: [
        .product(name: "SwiftProtobuf", package: "swift-protobuf"),
        .product(name: "GRPCProtobuf", package: "grpc-swift-protobuf"),
        .product(name: "GRPCCore", package: "grpc-swift-2"),
      ],
      path: "gen/swift"
    )
  ]
)
