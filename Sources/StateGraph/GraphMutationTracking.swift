/// The nodes whose committed values a tracked transaction should capture.
///
/// Targets are weak. Including a node more than once has no additional effect.
public struct GraphMutationTargets {
  private struct Target {
    weak var node: (any TypeErasedNode)?
  }

  private var targets: [ObjectIdentifier: Target] = [:]

  /// Creates an empty selection. An empty selection captures no writes.
  public init() {}

  /// Selects a particular node instance, independent of its name or value.
  public mutating func include<Value>(_ node: Stored<Value>) {
    targets[ObjectIdentifier(node)] = Target(node: node)
  }

  fileprivate func contains<Value>(_ node: Stored<Value>) -> Bool {
    targets[ObjectIdentifier(node)]?.node === node
  }
}

/// The writes captured by one successful ``withGraphMutationTracking(in:_:)`` call.
///
/// Nodes are weakly referenced. Their before and after values are retained as
/// assigned, without deep copying. Retaining a reference value can delay its
/// deinitialization. Prefer value-semantic data when comparing past states.
public struct GraphMutationSet {
  private final class Change<Value: SendableMetatype> {
    weak var node: Stored<Value>?
    let before: Value
    var after: Value

    init(_ node: Stored<Value>, before: Value, after: Value) {
      self.node = node
      self.before = before
      self.after = after
    }
  }

  private var changes: [ObjectIdentifier: AnyObject] = [:]

  /// Whether no selected node received a committed assignment.
  public var isEmpty: Bool { changes.isEmpty }

  /// Returns the values before the first write and after the final write to
  /// this node, or `nil` if it was not selected or received no committed write.
  public func change<Value>(for node: Stored<Value>) -> (before: Value, after: Value)? {
    guard let change = changes[ObjectIdentifier(node)] as? Change<Value>, change.node === node else {
      return nil
    }
    return (change.before, change.after)
  }

  fileprivate mutating func record<Value>(_ node: Stored<Value>, before: Value, after: Value) {
    let id = ObjectIdentifier(node)
    if let change = changes[id] as? Change<Value> {
      // Targets are fixed for this transaction and checked by reference identity.
      change.after = after
    } else {
      changes[id] = Change(node, before: before, after: after)
    }
  }
}

/// Owned by the outer writer until every synchronous batch has drained.
final class GraphMutationRecorder {
  private let targets: GraphMutationTargets
  private(set) var mutations = GraphMutationSet()

  init(targets: GraphMutationTargets) {
    self.targets = targets
  }

  func record<Value>(_ node: Stored<Value>, before: Value, after: Value) {
    guard targets.contains(node) else { return }
    mutations.record(node, before: before, after: after)
  }
}
