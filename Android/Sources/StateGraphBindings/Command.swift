import Foundation

@main
struct Command {
  static func main() {
    do {
      let args = CommandLine.arguments
      guard args.count == 6 else {
        throw GenerationError("Expected kotlin.package NativeLibrary input.swift output.swift output.kt")
      }
      let bindings = try GeneratedBindings(
        source: String(contentsOfFile: args[3], encoding: .utf8),
        kotlinPackage: args[1],
        library: args[2]
      )
      try write(bindings.swift, to: args[4])
      try write(bindings.kotlin, to: args[5])
    } catch {
      FileHandle.standardError.write(Data("StateGraphBindings: \(error)\n".utf8))
      exit(1)
    }
  }

  static func write(_ contents: String, to file: String) throws {
    // The Swift output sits beside user sources. Only replace our own files,
    // including those produced by the original example's generator.
    if FileManager.default.fileExists(atPath: file) {
      let existing = try String(contentsOfFile: file, encoding: .utf8)
      if existing == contents { return }
      let firstLine = existing.prefix { !$0.isNewline }
      let legacy = firstLine.hasPrefix("// Generated from ") &&
        firstLine.hasSuffix(".swift by GenerateBindings. Do not edit.")
      guard firstLine == GeneratedBindings.header || legacy else {
        throw GenerationError("Refusing to overwrite a non-generated file at \(file)")
      }
    }
    try contents.write(toFile: file, atomically: true, encoding: .utf8)
  }
}
