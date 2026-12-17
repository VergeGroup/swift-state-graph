import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

/// Turns a computed property body into a lazily cached graph node and a forwarding getter.
public struct GraphComputedMacro: PeerMacro, BodyMacro {

  public static func expansion(
    of node: AttributeSyntax,
    providingPeersOf declaration: some DeclSyntaxProtocol,
    in context: some MacroExpansionContext
  ) throws -> [DeclSyntax] {
    guard let variable = declaration.as(VariableDeclSyntax.self),
          variable.bindings.count == 1,
          let type = variable.typeSyntax?.trimmed,
          let body = variable.getBlock,
          !variable.isConstant,
          !variable.hasInitializer
    else {
      throw Error.requiresComputedProperty
    }

    if case .accessors(let accessors) = variable.bindings.first?.accessorBlock?.accessors {
      guard accessors.count == 1,
            let getter = accessors.first,
            getter.accessorSpecifier.tokenKind == .keyword(.get),
            getter.effectSpecifiers == nil
      else {
        throw Error.requiresSynchronousGetter
      }
    }

    let enclosingType = context.lexicalContext.first { $0.isProtocol(DeclGroupSyntax.self) }
    // Only the projection follows the property's isolation. A Computed node can
    // evaluate its rule synchronously on any executor, even after it escapes.
    let nonisolated = variable.modifiers.contains { $0.name.tokenKind == .keyword(.nonisolated) }
    let isolation = nonisolated ? "nonisolated " : ""
    let name = variable.name

    let projection = try VariableDeclSyntax("var $\(raw: name): Computed<\(type)>")
      .inheritAccessControl(with: variable)
      .trimmed

    // Construct Computed in the expansion, where Swift can select its Equatable
    // initializer. The generic backing only invokes this factory on a cache miss.
    if !variable.isStatic, let enclosingType {
      guard let owner = enclosingType.as(ClassDeclSyntax.self) else {
        throw Error.requiresClassOwner
      }
      let ownerType = owner.name.trimmed
      return [
        """
        @GraphIgnored
        private let _\(raw: name): GraphComputedBacking<\(ownerType), \(type)> = .init { owner in
          owner._compute_\(raw: name)()
        }
        """,
        """
        @GraphIgnored
        \(raw: isolation)\(projection) {
          _\(raw: name).node(owner: self) { rule in
            Computed<\(type)>(name: "\(raw: name)", rule: rule)
          }
        }
        """,
        """
        @GraphIgnored
        private nonisolated func _compute_\(raw: name)() -> \(type) {
        \(body.trimmed)
        }
        """,
      ]
    }

    let staticModifier = if variable.isStatic { "static " } else { "" }
    let backing: DeclSyntax
    let lookup: ExprSyntax
    if variable.isStatic && needsReceiverCache(enclosingType) {
      backing = """
        @GraphIgnored
        private static let _\(raw: name) = GraphComputedStaticBacking<\(type)>()
        """
      lookup = """
        _\(raw: name).node(for: self) { receiver in
          Computed<\(type)>(name: "\(raw: name)") { _ in
            receiver._compute_\(raw: name)()
          }
        }
        """
    } else {
      backing = """
        @GraphIgnored
        private \(raw: staticModifier)let _\(raw: name): GraphComputedGlobalBacking<\(type)> = .init {
          _compute_\(raw: name)()
        }
        """
      lookup = """
        _\(raw: name).node { rule in
          Computed<\(type)>(name: "\(raw: name)", rule: rule)
        }
        """
    }
    return [
      backing,
      """
      @GraphIgnored
      \(raw: isolation)\(raw: staticModifier)\(projection) {
        \(lookup)
      }
      """,
      """
      @GraphIgnored
      private nonisolated \(raw: staticModifier)func _compute_\(raw: name)() -> \(type) {
      \(body.trimmed)
      }
      """,
    ]
  }

  private static func needsReceiverCache(_ enclosingType: Syntax?) -> Bool {
    if let owner = enclosingType?.as(ClassDeclSyntax.self) {
      return !owner.modifiers.contains { $0.name.tokenKind == .keyword(.final) }
    }
    // An extension does not reveal whether its extended type is an inheritable
    // class. A single receiver still uses only the first slot.
    return enclosingType?.is(ExtensionDeclSyntax.self) == true
  }

  public static func expansion(
    of node: AttributeSyntax,
    providingBodyFor declaration: some DeclSyntaxProtocol & WithOptionalCodeBlockSyntax,
    in context: some MacroExpansionContext
  ) throws -> [CodeBlockItemSyntax] {
    guard declaration.is(AccessorDeclSyntax.self),
          let variable = context.lexicalContext.compactMap({ $0.as(VariableDeclSyntax.self) }).first
    else {
      return []
    }

    // The node captures its owner weakly. A temporary owner must survive the read.
    if !variable.isStatic, context.lexicalContext.contains(where: { $0.is(ClassDeclSyntax.self) }) {
      return ["return Swift.withExtendedLifetime(self) { self.$\(raw: variable.name).wrappedValue }"]
    }
    return ["return $\(raw: variable.name).wrappedValue"]
  }

  /// Describes declarations that cannot be represented by a cached, synchronous getter.
  private enum Error: Swift.Error, DiagnosticMessage {
    case requiresComputedProperty
    case requiresSynchronousGetter
    case requiresClassOwner

    var message: String {
      switch self {
      case .requiresComputedProperty:
        return "@GraphComputed requires a computed var with an explicit type; use @GraphComputed(.manual) for a manually initialized node"
      case .requiresSynchronousGetter:
        return "@GraphComputed requires a synchronous, read-only getter"
      case .requiresClassOwner:
        return "@GraphComputed instance properties require a class owner; use @GraphComputed(.manual) to store a node in a value type"
      }
    }

    var diagnosticID: MessageID { MessageID(domain: "GraphComputedMacro", id: "\(self)") }
    var severity: DiagnosticSeverity { .error }
  }
}
