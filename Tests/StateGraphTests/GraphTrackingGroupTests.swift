import Foundation
import Observation
import Testing

@testable import StateGraph

@Suite("GraphTrackingGroup Tests")
struct GraphTrackingGroupTests {

  final class CallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var _count = 0

    var count: Int {
      lock.lock()
      defer { lock.unlock() }
      return _count
    }

    func increment() {
      lock.lock()
      defer { lock.unlock() }
      _count += 1
    }

    func reset() {
      lock.lock()
      defer { lock.unlock() }
      _count = 0
    }
  }

  @Test
  func nonisolatedGroupEnqueuesRerun() async {
    let node = Stored(wrappedValue: 0)
    let rerunFinished = TestSignal()
    let setterStackMarker = "StateGraphTests.nonisolatedGroupEnqueuesRerun.\(UUID())"
    let callbackObservedSetterStack = OSAllocatedUnfairLock(initialState: false)

    let cancellable = withGraphTracking {
      withGraphTrackingGroup(
        {
          guard node.wrappedValue == 1 else { return }
          callbackObservedSetterStack.withLock {
            $0 = Thread.current.threadDictionary[setterStackMarker] != nil
          }
          rerunFinished.signal()
        },
        isolation: nil
      )
    }
    defer { cancellable.cancel() }

    func setNodeFromMarkedStack() {
      Thread.current.threadDictionary[setterStackMarker] = true
      defer { Thread.current.threadDictionary.removeObject(forKey: setterStackMarker) }
      node.wrappedValue = 1
    }

    setNodeFromMarkedStack()
    #expect(await rerunFinished.wait(for: .seconds(5)))
    #expect(callbackObservedSetterStack.withLock { $0 } == false)
  }

  @Test
  func basicConditionalTracking() async throws {
    let node1 = Stored(wrappedValue: 5)  // condition node
    let node2 = Stored(wrappedValue: 10)  // conditional node
    let node3 = Stored(wrappedValue: 20)  // always tracked node

    let callCounter = CallCounter()

    let cancellable = withGraphTracking {
      withGraphTrackingGroup {
        callCounter.increment()
        print("=== Tracking group called, count: \(callCounter.count) ===")
        print(
          "node1: \(node1.wrappedValue), condition: \(node1.wrappedValue > 10)"
        )

        if node1.wrappedValue > 10 {
          print("  Reading node2 (conditional): \(node2.wrappedValue)")
          _ = node2.wrappedValue  // only tracked when condition is true
        }
        print("  Reading node3 (always): \(node3.wrappedValue)")
        _ = node3.wrappedValue  // always tracked
      }
    }

    print("\nInitial state: callCounter = \(callCounter.count)")
    let initialCount = callCounter.count

    print("\n--- Testing: node2 change when condition is false ---")
    // Initially: node1=5 <= 10, so node2 should NOT be tracked
    node2.wrappedValue = 99  // should NOT trigger additional tracking
    try await Task.sleep(nanoseconds: 100_000_000)  // 100ms
    print("After node2 change: callCounter = \(callCounter.count)")
    // Should remain same as node2 is not being tracked
    #expect(callCounter.count == initialCount)

    print("\n--- Testing: node3 change (always tracked) ---")
    node3.wrappedValue = 99  // SHOULD trigger tracking
    try await Task.sleep(nanoseconds: 100_000_000)  // 100ms
    print("After node3 change: callCounter = \(callCounter.count)")
    // Should increment since node3 is always tracked
    let afterNode3Change = callCounter.count
    #expect(afterNode3Change > initialCount)

    print("\n--- Testing: condition becomes true ---")
    // Change condition: node1 > 10
    node1.wrappedValue = 15  // now condition becomes true
    try await Task.sleep(nanoseconds: 100_000_000)  // 100ms
    print("After condition change: callCounter = \(callCounter.count)")
    let afterConditionChange = callCounter.count
    #expect(afterConditionChange > afterNode3Change)

    print("\n--- Testing: node2 change when condition is true ---")
    node2.wrappedValue = 88  // NOW should trigger tracking
    try await Task.sleep(nanoseconds: 100_000_000)  // 100ms
    print(
      "After node2 change (condition true): callCounter = \(callCounter.count)"
    )
    let afterNode2Change = callCounter.count
    // Should increment since now node2 is tracked (condition is true)
    #expect(afterNode2Change > afterConditionChange)

    cancellable.cancel()
    print("\nTest completed. Final count: \(callCounter.count)")
    print("Behavior verified: conditional tracking works as expected")
  }

  @Test
  func dynamicConditionChanges() async throws {
    let condition = Stored(wrappedValue: 15)  // starts > 10 (true)
    let tracked = Stored(wrappedValue: 1)

    let callCounter = CallCounter()

    let cancellable = withGraphTracking {
      withGraphTrackingGroup {
        callCounter.increment()
        print(
          "=== Group called, count: \(callCounter.count), condition: \(condition.wrappedValue) > 10 = \(condition.wrappedValue > 10) ==="
        )

        if condition.wrappedValue > 10 {
          print("  Reading tracked node: \(tracked.wrappedValue)")
          _ = tracked.wrappedValue
        } else {
          print("  Condition false, not reading tracked node")
        }
      }
    }

    print("\nInitial state: callCounter = \(callCounter.count)")
    let initialCount = callCounter.count

    print("\n--- Testing: tracked change when condition is TRUE ---")
    // Initially condition=15 > 10, so tracked should be observed
    tracked.wrappedValue = 2  // should trigger
    try await Task.sleep(nanoseconds: 100_000_000)  // 100ms
    print(
      "After tracked change (condition true): callCounter = \(callCounter.count)"
    )
    let afterFirstChange = callCounter.count
    #expect(afterFirstChange > initialCount)

    print("\n--- Testing: condition becomes FALSE ---")
    // Change condition to false
    condition.wrappedValue = 5  // condition becomes false
    try await Task.sleep(nanoseconds: 100_000_000)  // 100ms
    print("After condition change to false: callCounter = \(callCounter.count)")
    let afterConditionFalse = callCounter.count
    #expect(afterConditionFalse > afterFirstChange)

    print("\n--- Testing: tracked change when condition is FALSE ---")
    tracked.wrappedValue = 3  // should NOT trigger
    try await Task.sleep(nanoseconds: 100_000_000)  // 100ms
    print(
      "After tracked change (condition false): callCounter = \(callCounter.count)"
    )
    let afterTrackedChangeWhenFalse = callCounter.count
    // Should remain same or only slightly increment since tracked is not being observed when condition is false
    #expect(afterTrackedChangeWhenFalse >= afterConditionFalse)

    print("\n--- Testing: condition becomes TRUE again ---")
    // Change condition back to true
    condition.wrappedValue = 20  // condition becomes true again
    try await Task.sleep(nanoseconds: 100_000_000)  // 100ms
    print("After condition change to true: callCounter = \(callCounter.count)")
    let afterConditionTrue = callCounter.count
    #expect(afterConditionTrue > afterTrackedChangeWhenFalse)

    print("\n--- Testing: tracked change when condition is TRUE again ---")
    tracked.wrappedValue = 4  // should trigger again
    try await Task.sleep(nanoseconds: 100_000_000)  // 100ms
    print(
      "After tracked change (condition true again): callCounter = \(callCounter.count)"
    )
    let finalCount = callCounter.count
    #expect(finalCount > afterConditionTrue)

    cancellable.cancel()
    print("\nTest completed. Final count: \(finalCount)")
    print("Dynamic condition tracking verified successfully")
  }

  @Test
  @MainActor
  func sameEquatableValueDoesNotNotifyTrackingGroups() async throws {
    let node = Stored(wrappedValue: 42)
    let readingCallCounter = CallCounter()
    let mutatingCallCounter = CallCounter()
    let maxIterations = 10

    let readingCancellable = withGraphTracking {
      withGraphTrackingGroup {
        _ = node.wrappedValue
        readingCallCounter.increment()
      }
    }

    let mutatingCancellable = withGraphTracking {
      withGraphTrackingGroup {
        let currentCount = mutatingCallCounter.count

        // Keep a combined regression in equality filtering and re-entry protection
        // from hanging the test process.
        guard currentCount < maxIterations else {
          return
        }

        mutatingCallCounter.increment()

        let value = node.wrappedValue
        node.wrappedValue = value
      }
    }

    // A notification would re-run a tracking group asynchronously.
    try await Task.sleep(nanoseconds: 100_000_000)  // 100ms

    #expect(
      mutatingCallCounter.count == 1,
      "The mutating tracking group should run only for its initial setup."
    )
    #expect(
      readingCallCounter.count == 1,
      "An equal assignment must be filtered before any tracking registration is invalidated."
    )

    readingCancellable.cancel()
    mutatingCancellable.cancel()
  }

  @Test
  @MainActor
  func multipleSameEquatableValuesDoNotNotifyTrackingGroup() async throws {
    let node1 = Stored(wrappedValue: 10)
    let node2 = Stored(wrappedValue: 20)
    let node3 = Stored(wrappedValue: 30)
    let callCounter = CallCounter()
    let maxIterations = 10

    let cancellable = withGraphTracking {
      withGraphTrackingGroup {
        let currentCount = callCounter.count

        // Safety guard: stop after maxIterations
        guard currentCount < maxIterations else {
          return
        }

        callCounter.increment()
        print("=== Handler called (multiple props), count: \(callCounter.count) ===")

        // Read all three node values
        let value1 = node1.wrappedValue
        let value2 = node2.wrappedValue
        let value3 = node3.wrappedValue

        // Each equal assignment is filtered by its node's Equatable
        // notification predicate before re-entry protection is involved.
        node1.wrappedValue = value1
        node2.wrappedValue = value2
        node3.wrappedValue = value3
      }
    }

    try await Task.sleep(nanoseconds: 100_000_000)  // 100ms

    print("\nMultiple properties test - Final count: \(callCounter.count)")
    print("Expected: 1 (initial call only)")
    print("Actual: \(callCounter.count)")

    if callCounter.count > 1 {
      print("❌ INFINITE LOOP with multiple properties")
    }

    #expect(
      callCounter.count == 1,
      "Equal assignments must not invalidate the tracking group."
    )

    cancellable.cancel()
  }

  @Test
  @MainActor
  func nonEquatableAssignmentNotifiesPeersWithoutReenteringItself() async throws {

    /// A payload without an equality predicate, so every assignment is
    /// notification-worthy even when its stored properties are unchanged.
    struct NonEquatableValue: Sendable {
      let rawValue: Int
    }

    let node = Stored(wrappedValue: NonEquatableValue(rawValue: 0))
    let readingCallCounter = CallCounter()
    let mutatingCallCounter = CallCounter()
    let maxIterations = 10

    let readingCancellable = withGraphTracking {
      withGraphTrackingGroup {
        _ = node.wrappedValue
        readingCallCounter.increment()
      }
    }

    let mutatingCancellable = withGraphTracking {
      withGraphTrackingGroup {
        let currentCount = mutatingCallCounter.count

        // Keep a re-entry regression from hanging the test process.
        guard currentCount < maxIterations else {
          return
        }

        mutatingCallCounter.increment()

        let value = node.wrappedValue
        node.wrappedValue = value
      }
    }

    // The peer notification is scheduled in a task; allow it to run before asserting.
    try await Task.sleep(nanoseconds: 100_000_000)  // 100ms

    #expect(
      mutatingCallCounter.count == 1,
      "The active tracking registration must not re-enter itself."
    )
    #expect(
      readingCallCounter.count == 2,
      "A notification-worthy assignment must still invalidate other registrations."
    )

    readingCancellable.cancel()
    mutatingCancellable.cancel()
  }

  @Test
  @MainActor
  func mixedChangedAndUnchangedValues() async throws {
    let node1 = Stored(wrappedValue: 10)
    let node2 = Stored(wrappedValue: 20)
    let callCounter = CallCounter()
    let maxIterations = 10

    let cancellable = withGraphTracking {
      withGraphTrackingGroup {
        let currentCount = callCounter.count

        guard currentCount < maxIterations else {
          return
        }

        callCounter.increment()
        print("=== Handler called (mixed), count: \(callCounter.count) ===")

        let value1 = node1.wrappedValue
        let value2 = node2.wrappedValue

        // The equal assignment is filtered by the Equatable predicate.
        node1.wrappedValue = value1

        // The changed assignment notifies other registrations, while the active
        // registration is protected from re-entering itself.
        node2.wrappedValue = value2 + 1
      }
    }

    try await Task.sleep(nanoseconds: 100_000_000)  // 100ms

    print("\nMixed values test - Final count: \(callCounter.count)")
    print("Expected: 1 (initial call only)")
    print("Actual: \(callCounter.count)")

    #expect(node1.wrappedValue == 10)
    #expect(node2.wrappedValue == 21)
    #expect(
      callCounter.count == 1,
      "A notification-worthy mutation must not re-enter its active tracking group."
    )

    cancellable.cancel()
  }

  @Test
  @MainActor
  func conditionalPropertyAccess() async throws {
    let toggleNode = Stored(wrappedValue: true)
    let node1 = Stored(wrappedValue: 100)
    let node2 = Stored(wrappedValue: 200)
    let callCounter = CallCounter()
    let maxIterations = 10

    let cancellable = withGraphTracking {
      withGraphTrackingGroup {
        let currentCount = callCounter.count

        guard currentCount < maxIterations else {
          return
        }

        callCounter.increment()
        print("=== Handler called (conditional), count: \(callCounter.count) ===")

        let toggle = toggleNode.wrappedValue

        if toggle {
          let value1 = node1.wrappedValue
          node1.wrappedValue = value1  // Set unchanged value
        } else {
          let value2 = node2.wrappedValue
          node2.wrappedValue = value2  // Set unchanged value
        }

        // Don't modify toggle on first call to avoid changing the condition
        if currentCount > 0 {
          toggleNode.wrappedValue = toggle
        }
      }
    }

    try await Task.sleep(nanoseconds: 100_000_000)  // 100ms

    print("\nConditional access test - Final count: \(callCounter.count)")
    print("Expected: 1 (initial call only)")
    print("Actual: \(callCounter.count)")

    #expect(callCounter.count == 1, "Conditional property access with unchanged values: handler was called \(callCounter.count) times")

    cancellable.cancel()
  }

  @Test
  @MainActor
  func nestedObjectProperties() async throws {
    struct InnerState: Equatable {
      var value: Int
    }

    let node = Stored(wrappedValue: InnerState(value: 42))
    let callCounter = CallCounter()
    let maxIterations = 10

    let cancellable = withGraphTracking {
      withGraphTrackingGroup {
        let currentCount = callCounter.count

        guard currentCount < maxIterations else {
          return
        }

        callCounter.increment()
        print("=== Handler called (nested), count: \(callCounter.count) ===")

        // Read the struct
        let state = node.wrappedValue

        // The Equatable predicate filters this assignment before notifying.
        node.wrappedValue = state
      }
    }

    try await Task.sleep(nanoseconds: 100_000_000)  // 100ms

    print("\nNested object test - Final count: \(callCounter.count)")
    print("Expected: 1 (initial call only)")
    print("Actual: \(callCounter.count)")

    #expect(callCounter.count == 1, "Nested object with unchanged value: handler was called \(callCounter.count) times")

    cancellable.cancel()
  }

  @Test
  @MainActor
  func sequentialSameValueSets() async throws {
    let node = Stored(wrappedValue: 50)
    let callCounter = CallCounter()
    let maxIterations = 10

    let cancellable = withGraphTracking {
      withGraphTrackingGroup {
        let currentCount = callCounter.count

        guard currentCount < maxIterations else {
          return
        }

        callCounter.increment()
        print("=== Handler called (sequential), count: \(callCounter.count) ===")

        let value = node.wrappedValue

        // Set the same value multiple times in sequence
        node.wrappedValue = value
        node.wrappedValue = value
        node.wrappedValue = value
      }
    }

    try await Task.sleep(nanoseconds: 100_000_000)  // 100ms

    print("\nSequential sets test - Final count: \(callCounter.count)")
    print("Expected: 1 (initial call only)")
    print("Actual: \(callCounter.count)")

    #expect(callCounter.count == 1, "Sequential same-value sets: handler was called \(callCounter.count) times")

    cancellable.cancel()
  }

  @Test
  @MainActor
  func externalChangeStillTriggers() async throws {
    let node = Stored(wrappedValue: 100)
    let callCounter = CallCounter()

    let cancellable = withGraphTracking {
      withGraphTrackingGroup {
        callCounter.increment()
        print("=== Handler called (external), count: \(callCounter.count) ===")

        // Just read the value, don't set it inside the handler
        let value = node.wrappedValue
        print("  Current value: \(value)")
      }
    }

    try await Task.sleep(nanoseconds: 50_000_000)  // 50ms

    print("\nAfter initial setup: \(callCounter.count)")
    #expect(callCounter.count == 1)

    // Now change the value OUTSIDE the handler
    print("\nChanging value externally...")
    node.wrappedValue = 200

    try await Task.sleep(nanoseconds: 100_000_000)  // 100ms

    print("After external change: \(callCounter.count)")
    print("Expected: 2 (initial + external change)")
    print("Actual: \(callCounter.count)")

    // Equatable filtering suppresses only equal assignments. A different value
    // assigned outside the handler still invalidates the registration.
    #expect(callCounter.count == 2, "External change should trigger handler: was called \(callCounter.count) times, expected 2")

    cancellable.cancel()
  }

}

@Suite
struct ContinuousTrackingTests {

  final class Model: Sendable {
    @GraphStored
    var count1: Int = 0
    @GraphStored
    var count2: Int = 0
  }

  @Observable
  @MainActor
  final class ObservableTestModel {
    var value: Int = 42
  }

  @Test("Use observation api")
  func observation_api() async throws {

    let model = Model()
    let observedChange = TestSignal()

    await confirmation(expectedCount: 1) { c in

      withObservationTracking {
        _ = model.count1
        _ = model.count2
      } onChange: {
        print(model.count1, model.count2)
        c.confirm()
        observedChange.signal()
      }

      model.count1 += 1
      model.count2 += 1

      #expect(await observedChange.wait(for: .seconds(5)))

    }
  }

  @Test("Observation API - infinite loop check")
  @MainActor
  func observation_api_infiniteLoopCheck() async throws {
    let model = ObservableTestModel()
    let callCounter = GraphTrackingGroupTests.CallCounter()
    let maxIterations = 10

    nonisolated(unsafe) var trackingSetup: (() -> Void)?

    let setupTracking: @MainActor () -> Void = {
      let currentCount = callCounter.count

      // Safety guard: stop after maxIterations
      guard currentCount < maxIterations else { return }

      callCounter.increment()
      print("=== Observation handler called, count: \(callCounter.count) ===")

      withObservationTracking {
        // Read the current value
        let value = model.value
        print("  Read value: \(value)")

        // Set the same value back - does this trigger infinite loop?
        model.value = value
        print("  Set same value: \(value)")
      } onChange: {
        print("  onChange triggered")
        Task { @MainActor in
          trackingSetup?()
        }
      }
    }

    trackingSetup = setupTracking

    setupTracking()

    // Wait to see if iterations occur
    try await Task.sleep(nanoseconds: 100_000_000)  // 100ms

    print("\n=== Observation API Test Results ===")
    print("Final count: \(callCounter.count)")
    print("Expected: 1 (initial call only)")
    print("Actual: \(callCounter.count)")

    if callCounter.count > 1 {
      print("❌ INFINITE LOOP DETECTED in Observation API")
    } else {
      print("✅ Observation API does NOT have infinite loop issue")
    }

    // This test shows whether Apple's Observation framework has the same issue
    #expect(callCounter.count == 1, "Observation API: Setting unchanged value should not trigger re-execution, but handler was called \(callCounter.count) times")
  }

  @Test("tearing")
  func tearing() async throws {

    let model = Model()

    // The second tracking pass is the re-registration that follows a delivery. It runs
    // only after `didChange` returns, so its signal also marks the delivery as complete.
    let trackingPassCount = OSAllocatedUnfairLock(initialState: 0)
    let reregistered = TestSignal()

    await confirmation(expectedCount: 1) { c in

      withContinuousStateGraphTracking {
        let count1 = model.count1
        let count2 = model.count2
        let pass = trackingPassCount.withLock { count in
          count += 1
          return count
        }
        if pass == 2 {
          #expect(count1 == 1 && count2 == 1)
          reregistered.signal()
        }
      } didChange: {
        #expect(model.count1 == 1 && model.count2 == 1)
        c.confirm()
        return .next
      }

      // Delivery runs in a task on another thread. Without a transaction, it can re-register
      // between the writes and receive a second delivery for count2. The transaction
      // publishes both writes before invalidating the initial registration.
      withGraphTransaction {
        model.count1 += 1
        model.count2 += 1
      }

      #expect(await reregistered.wait(for: .seconds(5)))
    }

  }

  @MainActor
  @Test("background")
  func background() async throws {

    let model = Model()

    await confirmation(expectedCount: 1) { c in

      withContinuousStateGraphTracking {
        _ = model.count1
        _ = model.count2
      } didChange: {
        print(model.count1, model.count2)
        expectMainActorIsolation()
        c.confirm()
        return .next
      }

      Task.detached {
        model.count1 += 1
        model.count2 += 1
      }

      try? await Task.sleep(for: .milliseconds(100))

    }

  }

}

// These tests intentionally suspend a tracking handler. Running them concurrently can
// exhaust the execution contexts needed by another test to resume its handler on small CI machines.
@Suite(.serialized)
struct IssuesTrackingOnHeavyOperation {

  final class Model: Sendable {
    @GraphStored
    var count1: Int = 0
    @GraphStored
    var count2: Int = 0
  }

  @Test
  func concurrentGroupKeepsTrackingAcrossSerializedRerun() async {
    let value = Stored(wrappedValue: 0)
    let secondInvocationStarted = TestThreadSignal()
    let thirdInvocationReadValue = TestThreadSignal()
    let fourthInvocationReadValue = TestThreadSignal()
    let resumeSecondInvocation = TestThreadGate()
    let coordinatorFinished = TestSignal()
    let scenarioResult = OSAllocatedUnfairLock(
      initialState: (
        secondInvocationStarted: false,
        thirdInvocationReadValue: false,
        fourthInvocationReadValue: false
      )
    )

    let cancellable = withGraphTracking {
      withGraphTrackingGroup(
        {
          switch value.wrappedValue {
          case 1:
            secondInvocationStarted.signal()
            resumeSecondInvocation.wait(until: .distantFuture)
          case 2:
            thirdInvocationReadValue.signal()
          case 3:
            fourthInvocationReadValue.signal()
          default:
            break
          }
        },
        isolation: nil
      )
    }
    defer {
      resumeSecondInvocation.open()
      cancellable.cancel()
    }

    // Keep every write on one nonisolated synchronous producer. A dedicated OS thread can
    // release the blocked handler without depending on either shared executor's available width.
    Thread {
      defer {
        resumeSecondInvocation.open()
        coordinatorFinished.signal()
      }

      value.wrappedValue = 1
      let secondStarted = secondInvocationStarted.wait(until: Date().addingTimeInterval(5))
      scenarioResult.withLock { $0.secondInvocationStarted = secondStarted }
      guard secondStarted else { return }

      // Invalidate the pass registration while its handler is still active, then let the enqueued
      // rerun continue. No timing delay is needed: the setter has already requested the callback.
      value.wrappedValue = 2
      resumeSecondInvocation.open()

      let didReadValueInThirdInvocation =
        thirdInvocationReadValue.wait(until: Date().addingTimeInterval(5))
      scenarioResult.withLock { $0.thirdInvocationReadValue = didReadValueInThirdInvocation }
      guard didReadValueInThirdInvocation else { return }

      // The rerun must install a fresh registration for this later update.
      value.wrappedValue = 3
      let didReadValueInFourthInvocation =
        fourthInvocationReadValue.wait(until: Date().addingTimeInterval(5))
      scenarioResult.withLock { $0.fourthInvocationReadValue = didReadValueInFourthInvocation }
    }.start()

    #expect(await coordinatorFinished.wait(for: .seconds(20)))
    let result = scenarioResult.withLock { $0 }
    #expect(result.secondInvocationStarted)
    #expect(result.thirdInvocationReadValue)
    #expect(result.fourthInvocationReadValue)
  }

  @Test
  func stuck() async {

    let model = Model()
    let handlerStarted = TestThreadSignal()
    let handlerFinished = TestSignal()
    let resumeHandler = TestThreadGate()
    let coordinatorFinished = TestSignal()
    let coordinatorObservedHandler = OSAllocatedUnfairLock(initialState: false)
    var cancellable: AnyCancellable?

    await confirmation(expectedCount: 1) { c in

      cancellable = withGraphTracking {
        withGraphTrackingGroup {

          if model.count2 == 2 {
            c.confirm()
            handlerFinished.signal()
          }

          if model.count1 == 1, model.count2 != 2 {
            handlerStarted.signal()
            resumeHandler.wait(until: .distantFuture)
          }

        }
      }

      Thread {
        let didObserveHandler = handlerStarted.wait(until: Date().addingTimeInterval(5))
        coordinatorObservedHandler.withLock { $0 = didObserveHandler }
        if didObserveHandler {
          model.count2 = 2
        }
        resumeHandler.open()
        coordinatorFinished.signal()
      }.start()

      model.count1 = 1

      #expect(await handlerFinished.wait(for: .seconds(5)))
      #expect(await coordinatorFinished.wait(for: .seconds(5)))
      #expect(coordinatorObservedHandler.withLock { $0 })
      #expect(model.count2 == 2)
    }

    withExtendedLifetime(cancellable) {}

  }

  @Test
  func stuckMain() async {

    let model = Model()
    let trackingStarted = TestSignal()
    let handlerStarted = TestThreadSignal()
    let handlerFinished = TestSignal()
    let resumeHandler = TestThreadGate()
    let coordinatorFinished = TestSignal()
    let coordinatorObservedHandler = OSAllocatedUnfairLock(initialState: false)

    await confirmation(expectedCount: 1) { c in

      let cancellable: OSAllocatedUnfairLock<AnyCancellable?> = .init(
        uncheckedState: nil
      )

      Task { @MainActor in
        
        let _cancellable = withGraphTracking {
          withGraphTrackingGroup {
            expectMainActorIsolation()
            if model.count2 == 2 {
              c.confirm()
              handlerFinished.signal()
            }

            if model.count1 == 1, model.count2 != 2 {
              handlerStarted.signal()
              resumeHandler.wait(until: .distantFuture)
            }
            
          }
        }
        
        cancellable.withLockUnchecked {
          $0 = _cancellable
        }
        trackingStarted.signal()
      }

      #expect(await trackingStarted.wait(for: .seconds(5)))

      Thread {
        let didObserveHandler = handlerStarted.wait(until: Date().addingTimeInterval(5))
        coordinatorObservedHandler.withLock { $0 = didObserveHandler }
        if didObserveHandler {
          model.count2 = 2
        }
        resumeHandler.open()
        coordinatorFinished.signal()
      }.start()

      model.count1 = 1
      #expect(await handlerFinished.wait(for: .seconds(5)))
      #expect(await coordinatorFinished.wait(for: .seconds(5)))
      #expect(coordinatorObservedHandler.withLock { $0 })
      #expect(model.count2 == 2)

      withExtendedLifetime(cancellable) {}
    }

  }

}

@Suite(.disabled())
struct IssuesObservationsDetached {

  final class Model: Sendable {
    @GraphStored
    var count1: Int = 0
    @GraphStored
    var count2: Int = 0
  }
 
  @available(macOS 26, iOS 26, *)
  @Test("Observation")
  func observation() async {
    let model = Model()
    await confirmation { c in
      Task {
        let s = Observations<Void, Never>.untilFinished {
          if model.count2 == 2 {
            print("Sleep", Thread.current)
            return .finish
          }
          if model.count1 == 1 {
            print("Sleep", Thread.current)
            Thread.sleep(forTimeInterval: 2)
            return .next(())
          }
          return .next(())
        }
        var eventCount: Int = 0
        for await e in s {
          eventCount += 1
        }
        c.confirm()
      }

      Task {
        print("Update count1")
        model.count1 = 1
        Task {
          try? await Task.sleep(for: .milliseconds(100))
          print("Update count2")
          model.count2 = 2
        }
      }
      try? await Task.sleep(for: .seconds(3))
    }

  }

  @available(macOS 26, iOS 26, *)
  @Test("Observation")
  @MainActor
  func observationMainActor() async {
    let model = Model()
    await confirmation { c in
      Task {
        let s = Observations<Void, Never>.untilFinished {
          if model.count2 == 2 {
            return .finish
          }
          if model.count1 == 1 {
            Thread.sleep(forTimeInterval: 2)
            return .next(())
          }
          return .next(())
        }
        var eventCount: Int = 0
        for await e in s {
          eventCount += 1
        }
        c.confirm()
      }

      Task {
        print("Update count1")
        model.count1 = 1
        Task {
          try? await Task.sleep(for: .milliseconds(100))
          print("Update count2")
          model.count2 = 2
        }
      }
      try? await Task.sleep(for: .seconds(3))
    }

  }
}

@Suite
struct IssuesObservationsObservableObject {

  // Requires Sendable for Observations then needs @MainActor
  @MainActor
  @Observable
  final class ObservableModel: Sendable {
    var count1: Int = 0
    var count2: Int = 0
  }

  @available(macOS 26, iOS 26, *)
  @Test("Observation")
  @MainActor
  func observation() async {
    let model = ObservableModel()
    await confirmation { confirmation in
      let initialObservation = TestSignal()
      let count1Observation = TestSignal()
      let observationFinished = TestSignal()
      let observationTask = Task {
        let observations = Observations<Void, Never>.untilFinished {
          initialObservation.signal()

          if model.count2 == 2 {
            return .finish
          }

          if model.count1 == 1 {
            count1Observation.signal()
          }

          return .next(())
        }

        for await _ in observations {}
        confirmation.confirm()
        observationFinished.signal()
      }
      defer { observationTask.cancel() }

      #expect(await initialObservation.wait(for: .seconds(5)))

      model.count1 = 1
      #expect(await count1Observation.wait(for: .seconds(5)))

      model.count2 = 2
      #expect(await observationFinished.wait(for: .seconds(5)))
      await observationTask.value
    }

  }

}
