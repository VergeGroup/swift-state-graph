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
    let nonisolated = variable.modifiers.contains { $0.name.tokenKind == .keyword(.nonisolated) }
    let mainActor = !nonisolated && usesMainActor(variable, enclosingType: enclosingType)
    let actorAttribute = mainActor ? "@MainActor " : ""
    let isolation = nonisolated ? "nonisolated " : ""
    let name = variable.name

    let nameLabel = mainActor ? "mainActorName" : "name"
    let projection = try VariableDeclSyntax("var $\(raw: name): Computed<\(type)>")
      .inheritAccessControl(with: variable)
      .trimmed

    if !variable.isStatic, let enclosingType {
      guard let owner = enclosingType.as(ClassDeclSyntax.self) else {
        throw Error.requiresClassOwner
      }
      let ownerType = owner.name.trimmed
      return [
        """
        @GraphIgnored
        private let _\(raw: name): GraphComputedBacking<\(ownerType), \(type)> = .init(\(raw: nameLabel): "\(raw: name)", ownerType: \(ownerType).self) { owner in
          owner._compute_\(raw: name)()
        }
        """,
        """
        @GraphIgnored
        \(raw: actorAttribute)\(raw: isolation)\(projection) {
          _\(raw: name).node(owner: self)
        }
        """,
        """
        @GraphIgnored
        \(raw: actorAttribute)private \(raw: isolation)func _compute_\(raw: name)() -> \(type) {
        \(body.trimmed)
        }
        """,
      ]
    }

    let staticModifier = if variable.isStatic { "static " } else { "" }
    return [
      """
      @GraphIgnored
      private \(raw: staticModifier)let _\(raw: name): GraphComputedGlobalBacking<\(type)> = .init(\(raw: nameLabel): "\(raw: name)") {
        _compute_\(raw: name)()
      }
      """,
      """
      @GraphIgnored
      \(raw: actorAttribute)\(raw: isolation)\(raw: staticModifier)\(projection) {
        _\(raw: name).node()
      }
      """,
      """
      @GraphIgnored
      \(raw: actorAttribute)private \(raw: isolation)\(raw: staticModifier)func _compute_\(raw: name)() -> \(type) {
      \(body.trimmed)
      }
      """,
    ]
  }

  private static func usesMainActor(
    _ variable: VariableDeclSyntax, enclosingType: Syntax?
  ) -> Bool {
    func hasMainActor(_ attributes: AttributeListSyntax) -> Bool {
      attributes.contains { element in
        guard let name = element.as(AttributeSyntax.self)?.attributeName.trimmedDescription
        else { return false }
        return name == "MainActor" || name == "Swift.MainActor" || name == "_Concurrency.MainActor"
      }
    }
    if hasMainActor(variable.attributes) { return true }
    guard let owner = enclosingType?.asProtocol(DeclGroupSyntax.self) else { return false }
    return hasMainActor(owner.attributes)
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
