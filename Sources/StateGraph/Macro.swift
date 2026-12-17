// Prefix public types used only by client-side macro expansions with "_".
// Refer to them through StateGraph:: so client declarations cannot shadow them.

/// Caches a computed property's body in a lazily created `Computed` node.
///
/// Reads track graph dependencies and reuse the cached value until a dependency changes.
/// Supports class instance, global, and static properties with a synchronous, read-only
/// body. Requires Swift 6.4. Keep the instance alive when reading its projected node.
///
/// An inherited static property caches a separate node for each receiving type.
/// Its body sees that type as `self`, even when a subclass is the first caller.
///
/// The projected `Computed` can evaluate on any executor. Swift checks the body
/// as `nonisolated`. On an actor-isolated class, mark thread-safe graph inputs
/// `nonisolated` so the body can read them. Mark this property `nonisolated` too
/// to expose both its getter and its projection outside the actor.
///
/// ```swift
/// @GraphComputed var doubled: Int { count * 2 }
/// ```
@attached(peer, names: prefixed(`$`), prefixed(_), prefixed(_compute_))
@attached(body)
public macro GraphComputed() = #externalMacro(module: "StateGraphMacro", type: "GraphComputedMacro")

/// Selects how a computed property receives its node.
public enum GraphComputedMode: Sendable {
  /// Initialize the projected `$value` node yourself.
  case manual
}

/// Exposes the value of a `Computed` node that you initialize through `$value`.
///
/// Use this form when the node needs an explicit capture list, a custom computation
/// context, or ownership independent of the enclosing model. Declare the property
/// without a body and initialize its projected node in the enclosing initializer.
///
/// ```swift
/// @GraphComputed(.manual) var doubled: Int
/// // In init: $doubled = .init { [count = $count] _ in count.wrappedValue * 2 }
/// ```
@attached(accessor, names: named(get))
@attached(peer, names: prefixed(`$`))
public macro GraphComputed(_ mode: GraphComputedMode) = #externalMacro(module: "StateGraphMacro", type: "GraphComputedManualMacro")

@attached(peer)
public macro GraphIgnored() = #externalMacro(module: "StateGraphMacro", type: "IgnoredMacro")

/// Creates an in-memory `Stored` node and forwarding property accessors.
///
/// For persistent values, use `GraphUserDefault`; its projected reference
/// handle delegates dependency tracking to an internal `Stored` node.
///
/// An initial value can supply the property's type. Without an initial value,
/// declare the type explicitly. An explicit type also provides context for
/// expressions such as `.init()`, `nil`, or an empty collection.
///
/// Example:
/// ```swift
/// @GraphStored var count = 0
/// @GraphStored var title: String
/// ```
@attached(accessor, names: named(init), named(get), named(set))
@attached(peer, names: prefixed(`$`), prefixed(`$__init_`))
public macro GraphStored() = #externalMacro(module: "StateGraphMacro", type: "GraphStoredMacro")

/// Zero-size storage used by `@GraphStored` to work around a Swift compiler bug.
///
/// After an init accessor with an empty `initializes` list runs, an initializer
/// that throws or returns `nil` before `self` is fully initialized can destroy
/// stored properties twice. This definite-initialization bug was reproduced
/// with Swift 6.4. The marker supplies an initialization target while assignments
/// continue to use the same `Stored` node.
///
/// This type is public so generated code in client modules can use the workaround.
public struct _GraphStoredInitMarker: Hashable, Sendable {
  public init() {}
}

@available(*, deprecated, renamed: "_GraphStoredInitMarker")
public typealias GraphStoredInitMarker = _GraphStoredInitMarker

#if canImport(os.lock)
@_exported import os.lock
#endif
