import StateGraph
@_spi(Generated) @testable import StateGraphAndroid
import Testing

struct AndroidBindingTests {
  private final class Counter: Sendable {
    @GraphStored var count: Int32 = 0
    @GraphComputed var isEven: Bool { count.isMultiple(of: 2) }
  }

  @Test
  func snapshotReadsCommittedValuesAndTracksSwiftChanges() async throws {
    let counter = Counter()
    let notifications = AllocatedLock(initialState: 0)
    let binding = AndroidBinding(counter, project: { ($0.count, $0.isEven) }) {
      notifications.withLock { $0 += 1 }
    }
    let handle = binding.retainedHandle()
    defer { AndroidBinding<Counter, (Int32, Bool)>.close(handle) }

    #expect(binding.snapshot.wrappedValue == (0, true))
    #expect(notifications.withLock { $0 } == 0)

    await Task.detached { counter.count = 3 }.value
    let deadline = ContinuousClock.now + .seconds(3)
    while notifications.withLock({ $0 }) == 0 && ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(notifications.withLock { $0 } > 0)
    #expect(binding.snapshot.wrappedValue == (3, false))

    // A Kotlin setter commits before the main thread reads the snapshot again.
    withGraphTransaction {
      AndroidBinding<Counter, (Int32, Bool)>.model(for: handle).count = 4
    }
    #expect(binding.snapshot.wrappedValue == (4, true))
  }
}
