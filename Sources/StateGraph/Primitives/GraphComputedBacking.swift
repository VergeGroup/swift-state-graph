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
        guard let owner = owner.value else {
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

  weak var value: Owner?

  init(_ value: Owner) {
    self.value = value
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
