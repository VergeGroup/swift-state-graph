#if canImport(Combine)
@_exported @preconcurrency import class Combine.AnyCancellable
#else
/// Owns a tracking scope on platforms without Combine. Explicit cancellation
/// and deinitialization share the same idempotent, thread-safe cancellation.
public final class AnyCancellable: Sendable, Hashable {
  private let scope: GraphTrackingCancellable

  init(_ scope: GraphTrackingCancellable) {
    self.scope = scope
  }

  public convenience init(_ cancel: @escaping @Sendable () -> Void) {
    self.init(GraphTrackingCancellable(onCancel: cancel))
  }

  deinit {
    cancel()
  }

  public func cancel() {
    scope.cancel()
  }

  public static func == (lhs: AnyCancellable, rhs: AnyCancellable) -> Bool {
    lhs === rhs
  }

  public func hash(into hasher: inout Hasher) {
    hasher.combine(ObjectIdentifier(self))
  }
}
#endif

final class Subscriptions: Sendable, Hashable {
  
  static func == (lhs: Subscriptions, rhs: Subscriptions) -> Bool {
    lhs === rhs
  }
  
  func hash(into hasher: inout Hasher) {
    hasher.combine(ObjectIdentifier(self))
  }
  
  let cancellables = AllocatedLock<[AnyCancellable]>(initialState: [])
  
  init() {
    
  }  
  
  func append(_ cancellable: AnyCancellable) {
    cancellables.withLock {
      $0.append(cancellable)
    }
  }

}
