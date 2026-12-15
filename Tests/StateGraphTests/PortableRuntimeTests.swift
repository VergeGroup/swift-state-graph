import StateGraph
import Testing

/// Exercises the macro and the tracking API together as a library client.
struct PortableRuntimeTests {
  private final class Model {
    @GraphStored var first = 0
    @GraphStored var second = 0
  }

  @Test @MainActor
  func trackingSeesOnlyTheCommittedValuesAndReleasesItsCaptures() async {
    enum Rollback: Error { case savepoint }
    let model = Model()
    let committed = TestSignal()
    var snapshots: [[Int]] = []
    weak var capture: Model?

    var subscription: AnyCancellable? = withGraphTracking {
      let resource = Model()
      capture = resource
      withGraphTrackingMap {
        [model.first, model.second]
      } onChange: { [resource] values in
        withExtendedLifetime(resource) {
          snapshots.append(values)
          if values == [1, 2] { committed.signal() }
        }
      }
    }

    withGraphTransaction {
      model.first = 1
      #expect(throws: Rollback.savepoint) {
        try withGraphTransaction {
          model.first = 99
          throw Rollback.savepoint
        }
      }
      #expect(model.first == 1)
      model.second = 2
    }

    #expect(await committed.wait(for: .seconds(5)))
    #expect(snapshots == [[0, 0], [1, 2]])
    #expect(subscription != nil)
    #expect(capture != nil)
    subscription = nil
    #expect(capture == nil)
  }

  @Test
  func cancellationAndDeinitRunTheActionOnlyOnce() {
    let count = AllocatedLock(initialState: 0)
    do {
      let subscription = AnyCancellable {
        count.withLock { $0 += 1 }
      }
      subscription.cancel()
      subscription.cancel()
    }
    #expect(count.withLock { $0 } == 1)
  }
}
