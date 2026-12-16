#if compiler(>=6.4)
import StateGraph
import Testing

@Suite
struct GraphComputedMainActorTests {
  @Test @MainActor
  func detachedReadsRecomputeAfterInvalidation() async {
    let model = MainActorCounter()
    let node: Computed<Int> = model.$doubled
    #expect(model.doubled == 2)
    #expect(node === model.$doubled)

    let result = await Task.detached {
      model.count = 3
      let value = node.wrappedValue
      model.count = 4
      return (value, model.doubled, model.$doubled === node)
    }.value
    #expect(result.0 == 6)
    #expect(result.1 == 8)
    #expect(result.2)
    #expect(model.doubled == 8)
  }

  @Test @MainActor
  func isolatedGetterStillProducesAnOrdinaryNode() async {
    let model = MainActorCounter()
    let node = model.$total
    let result = await Task.detached { node.wrappedValue }.value
    #expect(result == 3)
    withGraphTransaction {
      model.count = 3
      #expect(model.total == 9)
    }
    #expect(model.total == 9)
  }

  @Test @MainActor
  func resultDoesNotRequireSendable() {
    let model = MainActorCounter()
    #expect(model.reference === model.$reference.wrappedValue)
  }

  @Test @MainActor
  func projectedNodeDoesNotRetainOwner() {
    var model: MainActorCounter? = MainActorCounter()
    weak let owner = model
    let node: Computed<Int> = model!.$doubled
    #expect(node.wrappedValue == 2)
    model = nil
    withExtendedLifetime(node) {
      #expect(owner == nil)
    }
  }
}

private final class Reference {}

@MainActor
private final class MainActorCounter {
  @GraphStored nonisolated var count = 1
  @GraphComputed nonisolated var doubled: Int { count * 2 }
  @GraphComputed var total: Int { count + doubled }
  @GraphComputed var reference: Reference { Reference() }
}
#endif
