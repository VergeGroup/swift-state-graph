# Swift State Graph

A graph-based reactive state management library for Swift.
For managing external(escaping) state, inspired by the concepts of React, Jotai and Recoil.

![Swift 6.3+](https://img.shields.io/badge/Swift-6.3+-orange.svg)
![iOS 17+](https://img.shields.io/badge/iOS-17+-blue.svg)


```swift
let stored = Stored(wrappedValue: 1)
  
let computed = Computed { _ in 
  stored.wrappedValue * 2
}
  
print(
  stored.wrappedValue,
  computed.wrappedValue
)
```

## Quick Start

The computed-property syntax below requires Swift 6.4.

```swift
import StateGraph

final class Counter {
  @GraphStored var count = 0
  @GraphComputed var isEven: Bool {
    count % 2 == 0
  }
}

// Usage
let counter = Counter()
counter.count = 5
print(counter.isEven) // false - automatically computed
```

`@GraphStored` can infer its type from an initial value. Keep an explicit type
when there is no initial value or when the expression needs type context,
such as `nil`, `.init()`, or an empty collection.

## Why Swift State Graph?

### Automatic Dependency Tracking

Computed properties automatically track their dependencies and update when source values change:

```swift
@GraphStored var firstName: String = "John"
@GraphStored var lastName: String = "Doe"
@GraphComputed var fullName: String {
  "\(firstName) \(lastName)"
}
// Change firstName → fullName updates automatically
```

### Works with SwiftUI and UIKit

Native integration with SwiftUI's reactive system and UIKit through tracking APIs:

```swift
// SwiftUI - just use the properties
struct CounterView: View {
  let counter: Counter
  var body: some View {
    Text("\(counter.count)")
    Button("Up") { counter.count += 1 }
  }
}

// UIKit - use withGraphTracking
subscription = withGraphTracking {
  withGraphTrackingGroup {
    print(counter.count)    
  }
}
```

### Drop-in Observable Enhancement

Migrate from `@Observable` and gain automatic computed property updates:

```swift
// Before: Manual validation updates
@Observable class UserViewModel {
  var name = ""
  var isValid = false
  func validate() { isValid = !name.isEmpty }
}

// After: Automatic reactivity
final class UserViewModel {
  @GraphStored var name: String = ""
  @GraphComputed var isValid: Bool {
    !name.isEmpty
  }
}
```

### UserDefaults Composition

Persist a graph-aware value without changing the `Stored` primitive:

```swift
@GraphUserDefault("theme")
var theme: String = "light"
```

The projected value, `$theme`, is the reference-identity
`GraphUserDefault<String>` handle. Its reads participate in graph dependency
tracking, and its writes persist to UserDefaults.

## Installation

Add to your `Package.swift`:

```swift
dependencies: [
  .package(url: "https://github.com/VergeGroup/swift-state-graph.git", from: "1.0.0")
]
```

```swift
.target(
  name: "YourTarget",
  dependencies: ["StateGraph"]
)
```

### AsyncDataStore

Select the `StateGraphAsyncDataStore` library product to use the async store.
It provides both the `StateGraph` and `StateGraphAsyncDataStore` modules.

```swift
.product(name: "StateGraphAsyncDataStore", package: "swift-state-graph")
```

```swift
import StateGraphAsyncDataStore
```

Open the `AsyncDataStore` SwiftUI preview in the Development project to try
offset pagination and reload.

Each store runs its action handler on its own actor. Implement
`receive(action:header:context:on:)` with an `isolated AsyncDataStore<Self>`
parameter. Call `context.update { … }` directly in the handler to infer the
store from the caller's isolation. The initializer
transfers the header to the store actor, where `header` can be accessed.
The value follows the same `SendableMetatype` constraint as `Stored`.
To publish changes to multiple graph nodes together, open a synchronous
`withGraphTransaction` on the store actor after awaiting any work that
produces the changes. In the transaction closure, pass the store explicitly
with `context.update(on: store) { … }`.

`send` enqueues synchronously and `sendAndWait` uses the same queue. A
`.dropCurrent` submission cancels the running action when the actor processes
it. `value` and `phase` are synchronous, tracked reads.

### Dynamic Linking

`StateGraph`, `StateGraphAsyncDataStore`, and `StateGraphNormalization` are
dynamic library products. StateGraph owns process-wide tracking and
transaction context. Choose one product that provides the graph runtime for the
entire app, including its feature frameworks. Use `StateGraph` for the core
module alone or `StateGraphAsyncDataStore` for both modules.

The application target should embed the produced frameworks. Dependent dynamic
frameworks should link them without embedding additional copies.

With Tuist's native Swift Package integration, use the default `.runtime`
dependency from each feature framework and `.runtimeEmbedded` once from the
final application target:

```swift
// Feature framework
.package(product: "StateGraph")

// Application
.package(product: "StateGraph", type: .runtimeEmbedded)
.package(product: "StateGraphNormalization", type: .runtimeEmbedded)
```

For an app that uses the async store, use `StateGraphAsyncDataStore` in place
of `StateGraph` in both dependency declarations above.

`StateGraphNormalization` does not re-export `StateGraph`. Targets using graph
nodes together with normalization must link their chosen graph product and
`StateGraphNormalization`, and import both modules explicitly:

```swift
import StateGraph
import StateGraphNormalization
```

## Core Concepts

### Stored Nodes (`@GraphStored`)

Mutable containers that hold values and notify dependents when changed:

```swift
@GraphStored var count: Int = 0
count = 10  // Dependents are notified
```

### Computed Nodes (`@GraphComputed`)

Read-only values derived from other nodes. They:
- Automatically track dependencies
- Recalculate lazily when dependencies change
- Cache results until invalidated

```swift
@GraphComputed var doubled: Int {
  count * 2
}
```

`$doubled` exposes the cached `Computed<Int>` node. Class instance, global,
`nonisolated` global, and static properties are supported. An instance node uses
its owner's property body, so keep that owner alive while using the projected node.

A `Computed` node can evaluate on any executor. Swift checks the property body
as `nonisolated`. In a main-actor model, expose the graph inputs and any properties
you want to read from other actors as `nonisolated`:

```swift
@MainActor
final class Counter {
  @GraphStored nonisolated var count = 0
  @GraphComputed nonisolated var doubled: Int { count * 2 }
}
```

### Explicit Nodes (`@GraphComputed(.manual)`)

Use `@GraphComputed(.manual)` when you initialize the node yourself, for example to
choose a capture list or use `Computed.Context`. This form also works with Swift 6.3.

```swift
final class Counter {
  @GraphStored var count: Int = 0
  @GraphComputed(.manual) var doubled: Int

  init() {
    $doubled = .init { [count = $count] _ in count.wrappedValue * 2 }
  }
}
```

**Migration:** Existing body-less `@GraphComputed` declarations become
`@GraphComputed(.manual)`; their `$value` initialization remains the same. Alternatively,
move the calculation into a property body and use the new `@GraphComputed` syntax.

### Reactive Tracking

Observe changes without SwiftUI:

```swift
let subscription = withGraphTracking {
  withGraphTrackingGroup {
    print("Changed: \(model.count), \(model.name)")
  }
}
```

## SwiftUI Integration

### Basic Usage

Properties are automatically observed in SwiftUI views:

```swift
struct ItemListView: View {
  let store: ItemStore

  var body: some View {
    List(store.items) { item in
      Text(item.name)
    }
    TextField("New Item", text: store.$newItemName.binding)
  }
}
```

### Lifecycle Tracking

Use `.graphTracking` when a SwiftUI view needs to keep a `withGraphTracking`
subscription alive only while the view is visible:

```swift
struct AutoRefreshView: View {
  let model: RefreshModel

  var body: some View {
    Toggle("Auto Refresh", isOn: model.$isEnabled.binding)
      .graphTracking {
        withGraphTrackingMap {
          model.isEnabled
        } onChange: { isEnabled in
          if isEnabled {
            model.start()
          } else {
            model.stop()
          }
        }
      }
  }
}
```

### Environment Integration

Use `GraphObject` protocol for environment propagation:

```swift
final class AppState: GraphObject {
  @GraphStored var user: User?
  @GraphComputed var isLoggedIn: Bool {
    user != nil
  }
}

// Inject
ContentView().environment(appState)

// Access
@Environment(AppState.self) private var appState
```

## UIKit Integration

Use `withGraphTracking` to observe state changes:

```swift
class ViewController: UIViewController {
  private let viewModel = ViewModel()
  private var subscription: AnyCancellable?

  override func viewDidLoad() {
    super.viewDidLoad()

    subscription = withGraphTracking {
      withGraphTrackingMap {
        viewModel.items
      } onChange: { [weak self] items in
        self?.tableView.reloadData()
      }
    }
  }
}
```

## Documentation

For detailed guides, see the [Documentation](Sources/StateGraph/Documentation.docc/):

- [Core Concepts](Sources/StateGraph/Documentation.docc/Core-Concepts.md) - Stored, Computed, and dependency tracking
- [SwiftUI Integration](Sources/StateGraph/Documentation.docc/SwiftUI-Integration.md) - Bindings, GraphObject, Environment
- [UIKit Integration](Sources/StateGraph/Documentation.docc/UIKit-Integration.md) - withGraphTracking patterns
- [UserDefaults](Sources/StateGraph/Documentation.docc/UserDefaults.md) - Persistent values composed with Stored nodes
- [Data Normalization](Sources/StateGraph/Documentation.docc/Data-Normalization.md) - EntityStore for relational data
- [Migration from Observable](Sources/StateGraph/Documentation.docc/Migration-from-Observable.md) - Step-by-step guide

## Advanced Topics

### Nested Tracking

Groups and Maps can be nested. When a parent re-executes, nested children are automatically cancelled and recreated:

```swift
withGraphTrackingGroup {
  if viewModel.featureEnabled {
    withGraphTrackingGroup {
      // Only tracked when featureEnabled is true
      print("Feature value: \(viewModel.featureValue)")
    }
  }
}
```

### State Sharing

Share state between objects by assigning `@GraphStored` references:

```swift
final class ViewModel {
  @GraphStored var items: [Item]

  init(service: DataService) {
    $items = service.$items  // Shares the same node
  }
}
```

## Requirements

- Swift 6.3+
- Apple deployment targets include iOS 17+ and macOS 14+.

### Cross-compiling the core library for Android

Follow the [Swift SDK for Android setup guide](https://www.swift.org/documentation/articles/swift-sdk-for-android-getting-started.html)
to install matching versions of the open-source Swift toolchain and the
Swift SDK for Android, then link the Android NDK. To build for ARM64 at API
level 23 with Swift 6.4.2, run this command from the package root.

```sh
swift build --product StateGraph --swift-sdk swift-6.4.2-RELEASE_android \
  --triple aarch64-unknown-linux-android23
```

For x86_64 emulators, use `x86_64-unknown-linux-android23` instead.
SwiftPM builds the macro plugin on the host and produces `libStateGraph.so`
for Android. Apps must also bundle the required Swift runtime libraries.

The experimental [Android integration](Android) generates Kotlin
`MutableState` and `State` properties from a Swift model. The
[reading light example](Examples/AndroidCompose) uses the Swift package,
Compose library and Gradle plugin to build a runnable APK.

### Checking the core library on Windows 11 x64

Install [Swift for Windows](https://www.swift.org/install/windows/) with the
C++ build tools and Windows SDK. From the package root in PowerShell, check
that `swift --version` reports `x86_64-unknown-windows-msvc`, then run

```powershell
swift --version
swift build -c release --product StateGraph
swift test --filter PortableRuntimeTests
swift test --filter ThreadLocalTests
swift test
```

The product build includes the `StateGraphMacro` compiler plugin.
`PortableRuntimeTests` uses `@GraphStored` and `withGraphTransaction` and
checks tracking, savepoint rollback and subscription cleanup.
`ThreadLocalTests` covers thread isolation and reentrant cleanup at exit.

Without Combine, StateGraph supplies its own `AnyCancellable` for tracking.
Keep the token alive while observing. Call `cancel()` or release the token
to stop observing. SwiftUI integrations require SwiftUI.

## License

MIT License
