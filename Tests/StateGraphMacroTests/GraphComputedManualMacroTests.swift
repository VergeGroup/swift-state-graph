import SwiftSyntaxMacros
import SwiftSyntaxMacrosTestSupport
import XCTest
@testable import StateGraphMacro

final class GraphComputedManualMacroTests: XCTestCase {

  private let macros: [String: Macro.Type] = ["GraphComputed": GraphComputedManualMacro.self]

  func test_explicit_node_keeps_projected_initialization() {
    assertMacroExpansion(
      """
      final class Model {
        @GraphComputed(.manual)
        var doubled: Int

        init(node: Computed<Int>) {
          $doubled = node
        }
      }
      """,
      expandedSource: """
      final class Model {
        var doubled: Int {
          get {
            return $doubled.wrappedValue
          }
        }

        @GraphIgnored let $doubled: Computed<Int>

        init(node: Computed<Int>) {
          $doubled = node
        }
      }
      """,
      macros: macros,
      indentationWidth: .spaces(2)
    )
  }

  func test_public_projection_preserves_access_control() {
    assertMacroExpansion(
      """
      public struct Model {
        @GraphComputed(.manual)
        public var doubled: Int
      }
      """,
      expandedSource: """
      public struct Model {
        public var doubled: Int {
          get {
            return $doubled.wrappedValue
          }
        }

        @GraphIgnored
          public let $doubled: Computed<Int>
      }
      """,
      macros: macros,
      indentationWidth: .spaces(2)
    )
  }

  func test_body_diagnostic_points_to_graph_computed() {
    assertMacroExpansion(
      """
      final class Model {
        @GraphComputed(.manual)
        var doubled: Int { count * 2 }
      }
      """,
      expandedSource: """
      final class Model {
        var doubled: Int { count * 2 }
      }
      """,
      diagnostics: [
        DiagnosticSpec(
          message: "@GraphComputed(.manual) cannot have a body or property observers; use @GraphComputed for a computed body",
          line: 2,
          column: 3
        )
      ],
      macros: macros,
      indentationWidth: .spaces(2)
    )
  }
}
