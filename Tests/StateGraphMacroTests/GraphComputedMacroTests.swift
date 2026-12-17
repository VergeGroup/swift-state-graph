import SwiftSyntaxMacros
import SwiftSyntaxMacrosTestSupport
import XCTest
@testable import StateGraphMacro

final class GraphComputedMacroTests: XCTestCase {

  private let macros: [String: Macro.Type] = ["GraphComputed": GraphComputedMacro.self]

  #if compiler(>=6.4)
  func test_public_property_preserves_projected_access_control() {
    assertMacroExpansion(
      """
      public final class Model {
        @GraphComputed
        public var doubled: Int {
          count * 2
        }
      }
      """,
      expandedSource: """
      public final class Model {
        public var doubled: Int {
          return Swift.withExtendedLifetime(self) {
            self.$doubled.wrappedValue
          }
        }

        @GraphIgnored
        private let _doubled: GraphComputedBacking<Model, Int> = .init { owner in
          owner._compute_doubled()
        }

        @GraphIgnored
        public var $doubled: Computed<Int> {
          _doubled.node(owner: self) { rule in
            Computed<Int>(name: "doubled", rule: rule)
          }
        }

        @GraphIgnored
        private nonisolated func _compute_doubled() -> Int {
          count * 2
        }
      }
      """,
      macros: macros,
      indentationWidth: .spaces(2)
    )
  }

  func test_computed_body_property() {
    assertMacroExpansion(
      """
      final class Model {
        @GraphComputed
        var doubled: Int {
          count * 2
        }
      }
      """,
      expandedSource: """
      final class Model {
        var doubled: Int {
          return Swift.withExtendedLifetime(self) {
            self.$doubled.wrappedValue
          }
        }

        @GraphIgnored
        private let _doubled: GraphComputedBacking<Model, Int> = .init { owner in
          owner._compute_doubled()
        }

        @GraphIgnored
        var $doubled: Computed<Int> {
          _doubled.node(owner: self) { rule in
            Computed<Int>(name: "doubled", rule: rule)
          }
        }

        @GraphIgnored
        private nonisolated func _compute_doubled() -> Int {
          count * 2
        }
      }
      """,
      macros: macros,
      indentationWidth: .spaces(2)
    )
  }

  func test_top_level_computed_body_property() {
    assertMacroExpansion(
      """
      @GraphComputed
      var doubled: Int {
        count * 2
      }
      """,
      expandedSource: """
      var doubled: Int {
        return $doubled.wrappedValue
      }

      @GraphIgnored
      private let _doubled: GraphComputedGlobalBacking<Int> = .init {
        _compute_doubled()
      }

      @GraphIgnored
      var $doubled: Computed<Int> {
        _doubled.node { rule in
          Computed<Int>(name: "doubled", rule: rule)
        }
      }

      @GraphIgnored
      private nonisolated func _compute_doubled() -> Int {
        count * 2
      }
      """,
      macros: macros,
      indentationWidth: .spaces(2)
    )
  }

  func test_static_properties_with_one_receiver_keep_the_single_node_cache() {
    for owner in ["enum Model", "struct Model", "final class Model"] {
      assertMacroExpansion(
        """
        \(owner) {
          @GraphComputed
          static var doubled: Int {
            count * 2
          }
        }
        """,
        expandedSource: """
        \(owner) {
          static var doubled: Int {
            return $doubled.wrappedValue
          }

          @GraphIgnored
          private static let _doubled: GraphComputedGlobalBacking<Int> = .init {
            _compute_doubled()
          }

          @GraphIgnored
          static var $doubled: Computed<Int> {
            _doubled.node { rule in
              Computed<Int>(name: "doubled", rule: rule)
            }
          }

          @GraphIgnored
          private nonisolated static func _compute_doubled() -> Int {
            count * 2
          }
        }
        """,
        macros: macros,
        indentationWidth: .spaces(2)
      )
    }
  }

  func test_inherited_static_computation_uses_the_calling_type() {
    assertMacroExpansion(
      """
      class Model {
        @GraphComputed
        static var doubled: Int {
          count * 2
        }
      }
      """,
      expandedSource: """
      class Model {
        static var doubled: Int {
          return $doubled.wrappedValue
        }

        @GraphIgnored
        private static let _doubled = GraphComputedStaticBacking<Int>()

        @GraphIgnored
        static var $doubled: Computed<Int> {
          _doubled.node(for: self) { receiver in
            Computed<Int>(name: "doubled") { _ in
              receiver._compute_doubled()
            }
          }
        }

        @GraphIgnored
        private nonisolated static func _compute_doubled() -> Int {
          count * 2
        }
      }
      """,
      macros: macros,
      indentationWidth: .spaces(2)
    )
  }
  #endif
}
