// swift-tools-version: 5.9
import PackageDescription

let package = Package(
  name: "TraceKit",
  platforms: [.iOS(.v16), .macOS(.v13)],
  products: [
    .library(name: "TraceKit", targets: ["TraceKit"]),
    .library(name: "TraceKitUI", targets: ["TraceKitUI"]),
  ],
  targets: [
    .target(name: "TraceKit"), .target(name: "TraceKitUI", dependencies: ["TraceKit"]),
    .testTarget(name: "TraceKitTests", dependencies: ["TraceKit"]),
  ]
)
