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
    .package(url: "https://github.com/swiftlang/swift-java-jni-core.git", exact: "0.5.1"),
    .package(url: "https://github.com/swiftlang/swift-syntax.git", from: "604.0.0"),
  ],
  targets: [
    .executableTarget(
      name: "GenerateBindings",
      dependencies: [
        .product(name: "SwiftParser", package: "swift-syntax"),
        .product(name: "SwiftSyntax", package: "swift-syntax"),
      ]
    ),
    .testTarget(name: "ComposeBridgeTests", dependencies: ["ComposeBridge"]),
    .target(
      name: "ComposeBridge",
      dependencies: [
        .product(name: "StateGraph", package: "StateGraph"),
        .product(name: "SwiftJavaJNICore", package: "swift-java-jni-core"),
      ]
    ),
  ]
)
