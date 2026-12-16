#if compiler(>=6.4)
import StateGraph
import Testing

@Suite
struct GraphComputedMainActorTests {
  @Test @MainActor
  func cachedReadsAndTransactionsStayOnMainActor() {
    let model = MainActorCounter()
    let node: Computed<Int> = model.$doubled
    #expect(node === model.$doubled)
    #expect(model.evaluations == 0)
    #expect(model.doubled == 2)
    #expect(node.wrappedValue == 2)
    #expect(model.evaluations == 1)

    withGraphTransaction {
      model.count = 3
      #expect(model.doubled == 6)
    }
    #expect(node.wrappedValue == 6)
    #expect(model.total == 9)
    model.count = 4
    #expect(model.total == 12)
  }

  @Test
  nonisolated func explicitNonisolatedUsesOrdinaryNode() async {
    let model = await MainActorCounter()
    let node: Computed<Int> = model.$constant
    #expect(node.wrappedValue == 7)
    let doubled = await model.doubled
    #expect(doubled == 2)
  }

  @Test @MainActor
  func staticAndPropertyIsolation() {
    #expect(MainActorCounter.answer == 42)
    let model = PropertyIsolatedModel()
    #expect(model.answer == 42)
    #expect(globalAnswer == 42)
  }

  @Test
  func offActorEvaluationFailsBeforeRunningTheBody() async {
    await #expect(processExitsWith: .failure) {
      let model = await MainActorCounter()
      let node = await model.$answerWithoutChecks
      await Task.detached {
        _ = node.wrappedValue
      }.value
      withExtendedLifetime(model) {}
    }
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

@MainActor
private final class MainActorCounter {
  @GraphStored var count = 1
  var evaluations = 0

  @GraphComputed var doubled: Int {
    MainActor.preconditionIsolated()
    evaluations += 1
    return count * 2
  }

  @GraphComputed var answerWithoutChecks: Int { 42 }
  @GraphComputed var total: Int { count + doubled }
  @GraphComputed nonisolated var constant: Int { 7 }
  @GraphComputed static var answer: Int { isolatedAnswer() }
}

@MainActor @GraphComputed private var globalAnswer: Int { isolatedAnswer() }

private final class PropertyIsolatedModel {
  @MainActor @GraphComputed var answer: Int { isolatedAnswer() }
}

@MainActor private func isolatedAnswer() -> Int { 42 }
#endif
