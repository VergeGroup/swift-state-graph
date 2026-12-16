/// Lazily stores the computed node synthesized for an instance `@GraphComputed` property.
///
/// This type is public so macro expansions in client modules can reference it. Create graph
/// computed properties with `@GraphComputed` instead of using this type directly.
public struct GraphComputedBacking<
  Owner: AnyObject,
  Value: SendableMetatype
>: ~Copyable, @unchecked Sendable {

  private let name: StaticString
  private let rule: @Sendable (borrowing GraphComputedWeakOwner<Owner>) -> Value
  private let cachedNode: AllocatedLock<Computed<Value>?>

  public init(
    name: StaticString,
    ownerType: Owner.Type,
    rule: @escaping @Sendable (Owner) -> Value
  ) {
    self.name = name
    self.rule = { rule($0.requireOwner()) }
    self.cachedNode = .init(uncheckedState: nil)
  }

  /// Resolve the weak owner only after verifying the current executor.
  public init(
    mainActorName name: StaticString,
    ownerType: Owner.Type,
    rule: @escaping @MainActor @Sendable (Owner) -> Value
  ) where Value: Sendable {
    self.name = name
    self.rule = { owner in
      MainActor.assumeIsolated { rule(owner.requireOwner()) }
    }
    self.cachedNode = .init(uncheckedState: nil)
  }

  public func node(owner: Owner) -> Computed<Value> {
    cachedNode.withLockUnchecked { cachedNode in
      if let cachedNode {
        return cachedNode
      }

      let owner = GraphComputedWeakOwner(owner)
      let rule = self.rule
      let node = Computed<Value>(name: name) { _ in
        rule(owner)
      }
      cachedNode = node
      return node
    }
  }
}

/// Captures an instance without making its generated node retain the owner.
private struct GraphComputedWeakOwner<Owner: AnyObject>: ~Copyable, @unchecked Sendable {

  private weak var value: Owner?

  init(_ value: Owner) {
    self.value = value
  }

  func requireOwner() -> Owner {
    guard let value else {
      fatalError("GraphComputed owner was released before its computed node")
    }
    return value
  }
}

/// Lazily stores the computed node synthesized for a global or static `@GraphComputed` property.
///
/// This type is public so macro expansions in client modules can reference it. Create graph
/// computed properties with `@GraphComputed` instead of using this type directly.
public struct GraphComputedGlobalBacking<Value: SendableMetatype>: ~Copyable, @unchecked Sendable {

  private let name: StaticString
  private let rule: @Sendable () -> Value
  private let cachedNode: AllocatedLock<Computed<Value>?>

  public init(
    name: StaticString,
    rule: @escaping @Sendable () -> Value
  ) {
    self.name = name
    self.rule = rule
    self.cachedNode = .init(uncheckedState: nil)
  }

  /// Graph reads may hold locks and thread-local transaction state. Check the
  /// executor synchronously rather than dispatching the computation.
  public init(
    mainActorName name: StaticString,
    rule: @escaping @MainActor @Sendable () -> Value
  ) where Value: Sendable {
    self.init(name: name) {
      MainActor.assumeIsolated { rule() }
    }
  }

  public func node() -> Computed<Value> {
    cachedNode.withLockUnchecked { cachedNode in
      if let cachedNode {
        return cachedNode
      }

      let rule = self.rule
      let node = Computed<Value>(name: name) { _ in
        rule()
      }
      cachedNode = node
      return node
    }
  }
}
