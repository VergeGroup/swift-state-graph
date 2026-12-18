// swift-tools-version: 6.4
import PackageDescription

// Keep JNI and the host-side generator out of the core package's dependency graph.
let package = Package(
  name: "StateGraphAndroid",
  platforms: [.macOS(.v14)],
  products: [
    .library(name: "StateGraphAndroid", targets: ["StateGraphAndroid"]),
    .executable(name: "StateGraphBindings", targets: ["StateGraphBindings"]),
  ],
  dependencies: [
    .package(name: "StateGraph", path: ".."),
    .package(url: "https://github.com/swiftlang/swift-java-jni-core.git", exact: "0.5.1"),
    .package(url: "https://github.com/swiftlang/swift-syntax.git", from: "604.0.0"),
  ],
  targets: [
    .target(
      name: "StateGraphAndroid",
      dependencies: [
        .product(name: "StateGraph", package: "StateGraph"),
        .product(name: "SwiftJavaJNICore", package: "swift-java-jni-core"),
      ]
    ),
    .executableTarget(
      name: "StateGraphBindings",
      dependencies: [
        .product(name: "SwiftParser", package: "swift-syntax"),
        .product(name: "SwiftSyntax", package: "swift-syntax"),
      ]
    ),
    .testTarget(
      name: "StateGraphAndroidTests",
      dependencies: ["StateGraphAndroid", .product(name: "StateGraph", package: "StateGraph")]
    ),
    .testTarget(name: "StateGraphBindingsTests", dependencies: ["StateGraphBindings"]),
  ]
)
