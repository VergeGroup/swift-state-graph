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

/// Stores one node per receiving type for an inherited static `@GraphComputed`.
/// The macro passes the getter's metatype to both the cache and the computation.
public struct GraphComputedStaticBacking<Value: SendableMetatype>: ~Copyable, Sendable {
  private struct State: Sendable {
    var first: (key: ObjectIdentifier, node: Computed<Value>)?
    var others = Dictionary<ObjectIdentifier, Computed<Value>>()
  }

  private let cache = AllocatedLock(initialState: State())

  public init() {}

  public func node<Owner: SendableMetatype>(
    for receiver: Owner.Type,
    makeNode: (Owner.Type) -> Computed<Value>
  ) -> Computed<Value> {
    cache.withLockUnchecked { state in
      let key = ObjectIdentifier(receiver)
      // A single receiver never needs a dictionary lookup or insertion.
      guard let first = state.first else {
        let node = makeNode(receiver)
        state.first = (key, node)
        return node
      }
      if first.key == key { return first.node }
      if let node = state.others[key] { return node }

      let node = makeNode(receiver)
      state.others[key] = node
      return node
    }
  }
}
