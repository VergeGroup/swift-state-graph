import Foundation
@testable import StateGraphBindings
import Testing

struct GeneratorTests {
  private let source = """
    public final class Counter: Sendable {
      @GraphStored public var count: Int32 = 0
      @GraphStored public private(set) var label: String = ""
      @GraphStored private var hidden: Int = 0
      @GraphComputed public var isEven: Bool { count.isMultiple(of: 2) }
      public func reset_count() { count = 0 }
    }
    """

  @Test
  func generatesTheConsumersPackageAndLibraryOnBothSides() throws {
    let result = try GeneratedBindings(
      source: source, kotlinPackage: "example.second_app", library: "CounterKit"
    )
    #expect(result.kotlin.contains("package example.second_app"))
    #expect(result.kotlin.contains(#"System.loadLibrary("CounterKit")"#))
    #expect(result.kotlin.contains("import org.vergegroup.stategraph.compose.SwiftBinding"))
    #expect(result.kotlin.contains("fun rememberCounter()"))
    #expect(result.swift.contains("import StateGraphAndroid"))
    #expect(result.swift.contains("Java_example_second_1app_CounterJNI_reset_1count"))
    #expect(result.swift.contains("example/second_app/CounterValues"))
    #expect(result.swift.contains("(ILjava/lang/String;Z)V"))
  }

  @Test
  func generatesMutableDelegatesOnlyForWritableFields() throws {
    let result = try GeneratedBindings(source: source, kotlinPackage: "example", library: "CounterKit")
    #expect(result.kotlin.contains("val countState: MutableState<Int>"))
    #expect(result.kotlin.contains("var count: Int by countState"))
    #expect(result.kotlin.contains("val labelState: State<String>"))
    #expect(result.kotlin.contains("val isEven: Boolean by isEvenState"))
    for code in [result.kotlin, result.swift] {
      #expect(!code.contains("setLabel"))
      #expect(!code.contains("setIsEven"))
      #expect(!code.contains("hidden"))
    }
  }

  @Test
  func preservesAnExistingSourceAtTheOutputPath() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try source.write(to: url, atomically: true, encoding: .utf8)
    #expect(throws: GenerationError.self) {
      try Command.write(GeneratedBindings.header, to: url.path)
    }
    #expect(try String(contentsOf: url, encoding: .utf8) == source)
  }

  @Test
  func rejectsInvalidConfigurationAndUnsupportedTypes() {
    #expect(throws: GenerationError.self) {
      try GeneratedBindings(source: source, kotlinPackage: "bad..package", library: "CounterKit")
    }
    #expect(throws: GenerationError.self) {
      try GeneratedBindings(source: source, kotlinPackage: "example", library: "../CounterKit")
    }
    #expect(throws: GenerationError.self) {
      try Model(source: "class Data { @GraphStored public var names: [String] = [] }")
    }
  }
}
