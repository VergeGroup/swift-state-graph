#if canImport(os.log)
import os.log
#elseif DEBUG
import Foundation
#endif

/// Runtime diagnostics emitted by StateGraph during development.
///
/// Diagnostic settings are process-wide and thread-safe. They affect only developer
/// feedback and never change graph mutation or notification behavior.
public enum StateGraphDiagnostics {

  private struct State: Sendable {
    var isSelfInvalidationWarningEnabled = true
    var isNestedTransactionWarningEnabled = true
  }

  private static let state = AllocatedLock(initialState: State())

  /// Controls the warning emitted when a tracking handler suppresses its own invalidation.
  ///
  /// The mutation is still applied and peer registrations are notified normally. The
  /// suppressed one-shot registration is not restored to the invalidated node.
  ///
  /// The default value is `true`. StateGraph logging is disabled automatically in
  /// non-DEBUG builds regardless of this value.
  public static var isSelfInvalidationWarningEnabled: Bool {
    get {
      state.withLock { $0.isSelfInvalidationWarningEnabled }
    }
    set {
      state.withLock { $0.isSelfInvalidationWarningEnabled = newValue }
    }
  }

  /// Retains the former nested-transaction diagnostic preference for source compatibility.
  ///
  /// Nested graph transactions now create savepoints and emit no nesting warning.
  /// Reading and writing this preference remains supported, with a default of `true`,
  /// but its value has no effect on transaction behavior or diagnostics.
  @available(*, deprecated, message: "Nested graph transactions now support savepoints; this setting has no effect.")
  public static var isNestedTransactionWarningEnabled: Bool {
    get {
      state.withLock { $0.isNestedTransactionWarningEnabled }
    }
    set {
      state.withLock { $0.isNestedTransactionWarningEnabled = newValue }
    }
  }
}

enum Log {

#if DEBUG
  @TaskLocal
  static var selfInvalidationWarningObserver: (@Sendable () -> Void)?
#endif

#if canImport(os.log)
  static let generic = Logger(OSLog.makeOSLogInDebug { OSLog.init(subsystem: "state-graph", category: "generic") })
  static let tracking = Logger(
    OSLog.makeOSLogInDebug { OSLog.init(subsystem: "state-graph", category: "tracking") }
  )
#endif

  static func logSuppressedSelfInvalidation() {
#if DEBUG
    selfInvalidationWarningObserver?()
    let message =
      "A tracking handler invalidated its own active registration. The mutation was applied and peer registrations were notified, but this registration was not restored to the invalidated node."
#if canImport(os.log)
    tracking.warning("\(message, privacy: .public)")
#else
    FileHandle.standardError.write(Data("StateGraph warning: \(message)\n".utf8))
#endif
#endif
  }
}

#if canImport(os.log)
extension OSLog {
  
  @inline(__always)
  fileprivate static func makeOSLogInDebug(isEnabled: Bool = true, _ factory: () -> OSLog) -> OSLog {
#if DEBUG
    return factory()
#else
    return .disabled
#endif
  }
  
}
#endif
