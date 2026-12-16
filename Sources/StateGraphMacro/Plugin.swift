import SwiftCompilerPlugin
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

@main
struct Plugin: CompilerPlugin {
  let providingMacros: [Macro.Type] = [
    GraphViewMacro.self,
    GraphComputedMacro.self,
    GraphComputedManualMacro.self,
    IgnoredMacro.self,
    GraphStoredMacro.self,
  ]
}
