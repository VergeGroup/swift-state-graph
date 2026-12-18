// swift-tools-version: 6.4
import PackageDescription

let package = Package(
  name: "AndroidCompose",
  platforms: [.macOS(.v14)],
  products: [
    .library(name: "ComposeBridge", type: .dynamic, targets: ["ComposeBridge"])
  ],
  dependencies: [
    .package(name: "StateGraph", path: "../.."),
    .package(name: "StateGraphAndroid", path: "../../Android"),
  ],
  targets: [
    .target(
      name: "ComposeBridge",
      dependencies: [
        .product(name: "StateGraph", package: "StateGraph"),
        .product(name: "StateGraphAndroid", package: "StateGraphAndroid"),
      ]
    ),
    .testTarget(
      name: "ComposeBridgeTests",
      dependencies: ["ComposeBridge", .product(name: "StateGraphAndroid", package: "StateGraphAndroid")]
    ),
  ]
)
