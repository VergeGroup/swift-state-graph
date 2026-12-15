import Testing
@preconcurrency import StateGraph
import Foundation

// A main-actor job can run off the process's initial thread on Windows.
func expectMainActorIsolation(sourceLocation: Testing.SourceLocation = #_sourceLocation) {
  #if canImport(Darwin)
  #expect(Thread.isMainThread, sourceLocation: sourceLocation)
  #else
  MainActor.preconditionIsolated()
  #endif
}

@Suite("Actor Isolation Tests")
struct ActorIsolationTests {

  @Test @MainActor
  func withGraphTrackingGroupPreservesMainActorIsolation() async {
    let node = Stored(wrappedValue: 0)
    let updated = TestSignal()
    var calls = 0

    // Start withGraphTrackingGroup on MainActor
    let cancellable = withGraphTracking {
      withGraphTrackingGroup {
        expectMainActorIsolation()
        calls += 1
        if calls == 2 { updated.signal() }
        _ = node.wrappedValue // Track the node
      }
    }

    // Initial call should be on MainActor
    #expect(calls == 1)

    // Update from background thread
    await Task.detached {
      node.wrappedValue = 1
    }.value

    #expect(await updated.wait(for: .seconds(5)))

    // The handler should still be called on MainActor even though update came from background
    #expect(calls == 2)

    cancellable.cancel()
  }

  @Test @MainActor
  func onChangePreservesMainActorIsolation() async {
    let node = Stored(wrappedValue: 0)
    let updated = TestSignal()
    var calls = 0

    // Start onChange on MainActor
    let cancellable = withGraphTracking {
      withGraphTrackingMap {
        node.wrappedValue
      } onChange: { _ in
        expectMainActorIsolation()
        calls += 1
        if calls == 2 { updated.signal() }
      }
    }

    // Initial call should be on MainActor
    #expect(calls == 1)

    // Update from background thread
    await Task.detached {
      node.wrappedValue = 1
    }.value

    #expect(await updated.wait(for: .seconds(5)))

    // The onChange callback should still be called on MainActor
    #expect(calls == 2)

    cancellable.cancel()
  }
}
