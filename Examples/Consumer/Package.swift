// swift-tools-version: 5.9
import PackageDescription

let package = Package(
  name: "Consumer",
  platforms: [.macOS(.v13), .iOS(.v16)],
  dependencies: [.package(name: "TraceKit", path: "../..")],
  targets: [
    .executableTarget(
      name: "Consumer",
      dependencies: [
        .product(name: "TraceKit", package: "TraceKit"),
        .product(name: "TraceKitUI", package: "TraceKit"),
      ])
  ]
)
