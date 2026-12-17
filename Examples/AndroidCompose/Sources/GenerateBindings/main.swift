import Foundation
import SwiftParser
import SwiftSyntax

// The PoC deliberately supports one public model with scalar properties and
// parameterless actions. Fail at generation time for unsupported declarations.
struct Field {
  let name: String
  let swift: String
  let kotlin: String
  let jni: String
  let signature: String
  let writable: Bool

  var setter: String { "set" + name.prefix(1).uppercased() + name.dropFirst() }
}

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data("GenerateBindings: \(message)\n".utf8))
  exit(1)
}

func identifier(_ token: TokenSyntax) -> String {
  let name = token.text
  guard name.wholeMatch(of: /[A-Za-z][A-Za-z0-9]*/) != nil else {
    fail("Expected a simple identifier, got \(name)")
  }
  return name
}

guard CommandLine.arguments.count == 4 else {
  fail("Expected input.swift output.swift output.kt")
}
let source = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
let tree = Parser.parse(source: source)
let classes = tree.statements.compactMap { $0.item.as(ClassDeclSyntax.self) }
guard !tree.hasError, classes.count == 1, let model = classes.first else {
  fail("Expected a single model class")
}
let name = identifier(model.name)
var fields: [Field] = []
var actions: [String] = []
for member in model.memberBlock.members {
  if let property = member.decl.as(VariableDeclSyntax.self),
     property.modifiers.contains(where: { $0.name.text == "public" }) {
    let annotations = property.attributes.compactMap { $0.as(AttributeSyntax.self)?.attributeName.trimmedDescription }
    let stored = annotations.contains("GraphStored")
    guard stored || annotations.contains("GraphComputed") else { continue }
    guard !property.modifiers.contains(where: { $0.name.text == "static" }),
          property.bindings.count == 1, let binding = property.bindings.first,
          let token = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier,
          let type = binding.typeAnnotation?.type.trimmedDescription else {
      fail("Expected a single explicitly typed instance property: \(property.trimmedDescription)")
    }
    let writable = stored && !property.modifiers.contains { $0.detail?.detail.text == "set" }
    let mapping: (String, String, String)
    switch type {
    case "Bool": mapping = ("Boolean", "jboolean", "Z")
    case "Int32": mapping = ("Int", "jint", "I")
    case "Int", "Int64": mapping = ("Long", "jlong", "J")
    case "Float": mapping = ("Float", "jfloat", "F")
    case "Double": mapping = ("Double", "jdouble", "D")
    case "String": mapping = ("String", "jstring", "Ljava/lang/String;")
    default: fail("Unsupported type for \(token.text): \(type)")
    }
    fields.append(Field(name: identifier(token), swift: type, kotlin: mapping.0,
                        jni: mapping.1, signature: mapping.2, writable: writable))
  } else if let method = member.decl.as(FunctionDeclSyntax.self),
            method.modifiers.contains(where: { $0.name.text == "public" }) {
    guard method.signature.parameterClause.parameters.isEmpty,
          method.signature.effectSpecifiers == nil, method.signature.returnClause == nil,
          !method.modifiers.contains(where: { $0.name.text == "static" }) else {
      fail("Expected a synchronous, parameterless action: \(method.name.text)")
    }
    actions.append(identifier(method.name))
  }
}
guard !fields.isEmpty else { fail("No public graph properties in \(name)") }

let values = "\(name)Values"
let native = "\(name)JNI"
let javaPackage = "org.vergegroup.stategraph"
let prefix = "Java_\(javaPackage.replacingOccurrences(of: ".", with: "_"))_\(native)_"
let path = javaPackage.replacingOccurrences(of: ".", with: "/")
let header = "// Generated from \(name).swift by GenerateBindings. Do not edit."
let writable = fields.filter(\.writable)

let swift = """
\(header)
import StateGraph
import SwiftJavaJNICore

private struct \(values): Sendable {
\(fields.map { "  let \($0.name): \($0.swift)" }.joined(separator: "\n"))
}

private typealias Binding = ComposeBinding<\(name), \(values)>

@_cdecl("\(prefix)open")
public func openBinding(_ env: JNIEnvironment, _ receiver: jobject, _ callback: jobject) -> jlong {
  Binding.open(env, callback, \(name)()) { model in
    \(values)(
\(fields.map { "      \($0.name): model.\($0.name)" }.joined(separator: ",\n"))
    )
  }
}

@_cdecl("\(prefix)read")
public func readBinding(_ env: JNIEnvironment, _ receiver: jobject, _ handle: jlong) -> jobject? {
  guard let type = env.interface.FindClass(env, "\(path)/\(values)"),
        let initID = env.interface.GetMethodID(env, type, "<init>", "(\(fields.map(\.signature).joined()))V")
  else { return nil }
  let values = Binding.instance(handle).snapshot.wrappedValue
  let args = [
\(fields.map { "    argument(values.\($0.name), in: env)" }.joined(separator: ",\n"))
  ]
  return env.interface.NewObjectA(env, type, initID, args)
}

@_cdecl("\(prefix)close")
public func closeBinding(_ env: JNIEnvironment, _ receiver: jobject, _ handle: jlong) {
  Binding.close(handle)
}

\(writable.map { field in
  let conversion = field.swift == "String"
    ? "guard let newValue = swiftString(value, in: env) else { return }"
    : "let newValue = \(field.swift)(fromJNI: value, in: env)"
  return """
  @_cdecl("\(prefix)\(field.setter)")
  public func \(field.setter)(_ env: JNIEnvironment, _ receiver: jobject, _ handle: jlong, _ value: \(field.jni)) {
    \(conversion)
    withGraphTransaction {
      Binding.instance(handle).model.\(field.name) = newValue
    }
  }
  """
}.joined(separator: "\n\n"))

\(actions.map { action in
  """
  @_cdecl("\(prefix)\(action)")
  public func \(action)(_ env: JNIEnvironment, _ receiver: jobject, _ handle: jlong) {
    Binding.instance(handle).model.\(action)()
  }
  """
}.joined(separator: "\n\n"))

"""

let kotlin = """
\(header)
package \(javaPackage)

import androidx.compose.runtime.*

private data class \(values)(
\(fields.map { "    val \($0.name): \($0.kotlin)," }.joined(separator: "\n"))
)

private object \(native) {
    init { System.loadLibrary("ComposeBridge") }
    external fun open(callback: Runnable): Long
    external fun read(handle: Long): \(values)
    external fun close(handle: Long)
\(writable.map { "    external fun \($0.setter)(handle: Long, value: \($0.kotlin))" }.joined(separator: "\n"))
\(actions.map { "    external fun \($0)(handle: Long)" }.joined(separator: "\n"))
}

@Stable
class \(name) : AutoCloseable, RememberObserver {
    private val binding = SwiftBinding(\(native)::open, \(native)::read, \(native)::close)

\(fields.map { field in
  let property = field.name
  let projection = "\(values)::\(property)"
  let delegate = field.writable
    ? "mutableState(\(projection), \(native)::\(field.setter))"
    : "state(\(projection))"
  return """
      val \(property)State: \(field.writable ? "MutableState" : "State")<\(field.kotlin)> = binding.\(delegate)
      \(field.writable ? "var" : "val") \(property): \(field.kotlin) by \(property)State
  """
}.joined(separator: "\n\n"))

\(actions.map { "    fun \($0)() = binding.perform(\(native)::\($0))" }.joined(separator: "\n"))

    override fun close() = binding.close()
    override fun onRemembered() = Unit
    override fun onForgotten() = close()
    override fun onAbandoned() = close()
}

@Composable
fun remember\(name)(): \(name) = remember { \(name)() }

"""

for (file, contents) in zip(CommandLine.arguments.dropFirst(2), [swift, kotlin]) {
  if (try? String(contentsOfFile: file, encoding: .utf8)) != contents {
    try contents.write(toFile: file, atomically: true, encoding: .utf8)
  }
}
