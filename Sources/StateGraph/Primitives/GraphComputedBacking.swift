/// Lazily stores the computed node synthesized for an instance `@GraphComputed` property.
///
/// This type is public so macro expansions in client modules can reference it. Create graph
/// computed properties with `@GraphComputed` instead of using this type directly.
public struct GraphComputedBacking<
  Owner: AnyObject,
  Value: SendableMetatype
>: ~Copyable, @unchecked Sendable {

  private let rule: @Sendable (Owner) -> Value
  private let cachedNode: AllocatedLock<Computed<Value>?>

  public init(
    rule: @escaping @Sendable (Owner) -> Value
  ) {
    self.rule = rule
    self.cachedNode = .init(uncheckedState: nil)
  }

  /// A direct getter has a valid receiver even after Swift stops loading weak
  /// references in deinit. Keep it available only for this synchronous read.
  public func read(owner: Owner, node: Computed<Value>) -> Value {
    weak var liveOwner = owner
    if liveOwner != nil {
      return withExtendedLifetime(owner) { node.wrappedValue }
    }

    // A dirty node can refresh upstream properties before entering their getters.
    // Make the receiver available to those rules as well, on this thread only.
    var owners = ThreadLocal.deinitializingOwners.value ?? [:]
    owners[ObjectIdentifier(owner)] = owner
    return ThreadLocal.deinitializingOwners.withValue(owners) {
      node.wrappedValue
    }
  }

  public func node(
    owner: Owner,
    makeNode: (@escaping @Sendable (inout Computed<Value>.Context) -> Value) -> Computed<Value>
  ) -> Computed<Value> {
    cachedNode.withLockUnchecked { cachedNode in
      if let cachedNode {
        return cachedNode
      }

      let owner = GraphComputedWeakOwner(owner)
      let rule = self.rule
      let node = makeNode { _ in
        guard let owner = owner.resolve() else {
          fatalError("GraphComputed owner was released before its computed node")
        }
        return rule(owner)
      }
      cachedNode = node
      return node
    }
  }
}

/// Captures an instance without making its generated node retain the owner.
private struct GraphComputedWeakOwner<Owner: AnyObject>: ~Copyable, @unchecked Sendable {

  private weak var value: Owner?
  private let id: ObjectIdentifier

  init(_ value: Owner) {
    self.value = value
    self.id = ObjectIdentifier(value)
  }

  func resolve() -> Owner? {
    value ?? (ThreadLocal.deinitializingOwners.value?[id] as? Owner)
  }
}

/// Lazily stores the computed node synthesized for a global or static `@GraphComputed` property.
///
/// This type is public so macro expansions in client modules can reference it. Create graph
/// computed properties with `@GraphComputed` instead of using this type directly.
public struct GraphComputedGlobalBacking<Value: SendableMetatype>: ~Copyable, @unchecked Sendable {

  private let rule: @Sendable () -> Value
  private let cachedNode: AllocatedLock<Computed<Value>?>

  public init(
    rule: @escaping @Sendable () -> Value
  ) {
    self.rule = rule
    self.cachedNode = .init(uncheckedState: nil)
  }

  public func node(
    makeNode: (@escaping @Sendable (inout Computed<Value>.Context) -> Value) -> Computed<Value>
  ) -> Computed<Value> {
    cachedNode.withLockUnchecked { cachedNode in
      if let cachedNode {
        return cachedNode
      }

      let rule = self.rule
      let node = makeNode { _ in
        rule()
      }
      cachedNode = node
      return node
    }
  }
}
