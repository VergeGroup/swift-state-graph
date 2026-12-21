import Foundation
import SwiftParser
import SwiftSyntax

struct GenerationError: Error, CustomStringConvertible {
  let description: String
  init(_ description: String) { self.description = description }
}

// The generator only accepts simple names. In particular a package name or
// library name cannot inject syntax into the generated source.
func isIdentifier(_ name: String) -> Bool {
  name.wholeMatch(of: /[A-Za-z][A-Za-z0-9_]*/) != nil
}

private func identifier(_ token: TokenSyntax) throws -> String {
  guard isIdentifier(token.text) else {
    throw GenerationError("Expected a simple identifier, got \(token.text)")
  }
  return token.text
}

struct Field {
  let name: String
  let swift: String
  let writable: Bool
  let kotlin: String
  let parameter: String
  let signature: String

  var setter: String { "set" + name.prefix(1).uppercased() + name.dropFirst() }

  init(name: String, type: String, writable: Bool) throws {
    self.name = name
    self.swift = type
    self.writable = writable
    // Both supported Android ABIs have a 64-bit Swift Int.
    switch type {
    case "Bool": (kotlin, parameter, signature) = ("Boolean", "UInt8", "Z")
    case "Int32": (kotlin, parameter, signature) = ("Int", "Int32", "I")
    case "Int", "Int64": (kotlin, parameter, signature) = ("Long", "Int64", "J")
    case "Float": (kotlin, parameter, signature) = ("Float", "Float", "F")
    case "Double": (kotlin, parameter, signature) = ("Double", "Double", "D")
    case "String": (kotlin, parameter, signature) = ("String", "AndroidJNI.Object", "Ljava/lang/String;")
    default: throw GenerationError("Unsupported type for \(name): \(type)")
    }
  }

  var conversion: String {
    switch swift {
    case "String": "guard let newValue = AndroidJNI.string(value, in: env) else { return }"
    case "Bool": "let newValue = value != 0"
    case "Int": "let newValue = Int(value)"
    default: "let newValue = value"
    }
  }
}

struct Model {
  let name: String
  private(set) var fields: [Field] = []
  private(set) var actions: [String] = []

  init(source: String) throws {
    let tree = Parser.parse(source: source)
    let classes = tree.statements.compactMap { $0.item.as(ClassDeclSyntax.self) }
    guard !tree.hasError, classes.count == 1, let model = classes.first else {
      throw GenerationError("Expected a single model class")
    }

    name = try identifier(model.name)
    for member in model.memberBlock.members {
      if let property = member.decl.as(VariableDeclSyntax.self),
         property.modifiers.contains(where: { $0.name.text == "public" }) {
        let annotations = property.attributes.compactMap {
          $0.as(AttributeSyntax.self)?.attributeName.trimmedDescription
        }
        let stored = annotations.contains("GraphStored")
        guard stored || annotations.contains("GraphComputed") else { continue }
        guard !property.modifiers.contains(where: { $0.name.text == "static" }),
              property.bindings.count == 1, let binding = property.bindings.first,
              let token = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier,
              let type = binding.typeAnnotation?.type.trimmedDescription else {
          throw GenerationError("Expected one explicitly typed instance property: \(property.trimmedDescription)")
        }
        let writable = stored && !property.modifiers.contains { $0.detail?.detail.text == "set" }
        fields.append(try Field(name: identifier(token), type: type, writable: writable))
      } else if let method = member.decl.as(FunctionDeclSyntax.self),
                method.modifiers.contains(where: { $0.name.text == "public" }) {
        guard method.signature.parameterClause.parameters.isEmpty,
              method.signature.effectSpecifiers == nil, method.signature.returnClause == nil,
              !method.modifiers.contains(where: { $0.name.text == "static" }) else {
          throw GenerationError("Expected a synchronous, parameterless action: \(method.name.text)")
        }
        actions.append(try identifier(method.name))
      }
    }
    guard !fields.isEmpty else { throw GenerationError("No public graph properties in \(name)") }
  }
}
