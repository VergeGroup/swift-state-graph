#if compiler(>=6.4)
import Testing
import StateGraph

@Suite
struct GraphComputedTests {

  @Test
  func unchangedParitySkipsDownstreamEvaluation() {
    let model = ParityModel()
    StaticParity.evaluations.withLock { $0 = 0 }
    for (count, expected, evaluations) in [(0, "even", 1), (2, "even", 1), (3, "odd", 2)] {
      model.count = count
      StaticParity.count = count
      #expect(model.label == expected)
      #expect(model.evaluations == evaluations)
      #expect(StaticParity.label == expected)
      #expect(StaticParity.evaluations.withLock { $0 } == evaluations)
    }
  }

  @Test
  func contextResolvesToTheOriginalProperty() {
    let model = ContextModel()
    #expect(model.doubled == 4)
    model.context = 3
    #expect(model.doubled == 6)
    #expect(ContextModel.tripled == 12)
  }

  @Test
  func projectedNodeDoesNotRetainItsOwner() {
    var model: ComputedBodyModel? = ComputedBodyModel()
    weak let owner = model
    let node = model!.$doubled
    #expect(node.wrappedValue == 2)

    model = nil
    withExtendedLifetime(node) {
      #expect(owner == nil)
    }
  }

  @Test
  func computedBodyReadsThroughComputedNode() {
    let model = ComputedBodyModel()

    #expect(model.doubledComputeCount == 0)
    #expect(model.$doubled === model.$doubled)
    #expect(model.doubledComputeCount == 0)

    #expect(model.doubled == 2)
    #expect(model.doubledComputeCount == 1)

    #expect(model.doubled == 2)
    #expect(model.doubledComputeCount == 1)

    model.count = 3
    #expect(model.doubledComputeCount == 1)

    #expect(model.doubled == 6)
    #expect(model.doubledComputeCount == 2)

    #expect(model.doubled == 6)
    #expect(model.doubledComputeCount == 2)
  }

  @Test
  func topLevelComputedBodyReadsThroughComputedNode() {
    topLevelComputedBodyCount = 1
    topLevelComputedBodyComputeCount.withLock { $0 = 0 }

    #expect(topLevelComputedBodyDoubledComputeCount == 0)

    #expect(topLevelComputedBodyDoubled == 2)
    #expect(topLevelComputedBodyDoubledComputeCount == 1)

    #expect(topLevelComputedBodyDoubled == 2)
    #expect(topLevelComputedBodyDoubledComputeCount == 1)

    topLevelComputedBodyCount = 3
    #expect(topLevelComputedBodyDoubledComputeCount == 1)

    #expect(topLevelComputedBodyDoubled == 6)
    #expect(topLevelComputedBodyDoubledComputeCount == 2)

    #expect(topLevelComputedBodyDoubled == 6)
    #expect(topLevelComputedBodyDoubledComputeCount == 2)
  }

  @Test
  func nonisolatedTopLevelComputedBodyCompilesAndReadsThroughComputedNode() {
    nonisolatedTopLevelComputedBodyCount = 1
    nonisolatedTopLevelComputedBodyComputeCount.withLock { $0 = 0 }

    #expect(nonisolatedTopLevelComputedBodyDoubledComputeCount == 0)

    #expect(nonisolatedTopLevelComputedBodyDoubled == 2)
    #expect(nonisolatedTopLevelComputedBodyDoubledComputeCount == 1)

    #expect(nonisolatedTopLevelComputedBodyDoubled == 2)
    #expect(nonisolatedTopLevelComputedBodyDoubledComputeCount == 1)

    nonisolatedTopLevelComputedBodyCount = 3
    #expect(nonisolatedTopLevelComputedBodyDoubledComputeCount == 1)

    #expect(nonisolatedTopLevelComputedBodyDoubled == 6)
    #expect(nonisolatedTopLevelComputedBodyDoubledComputeCount == 2)

    #expect(nonisolatedTopLevelComputedBodyDoubled == 6)
    #expect(nonisolatedTopLevelComputedBodyDoubledComputeCount == 2)
  }

  @Test
  func staticComputedBodyReadsThroughComputedNode() {
    StaticComputedBodyModel.count = 1
    StaticComputedBodyModel.doubledComputeCount.withLock { $0 = 0 }

    #expect(StaticComputedBodyModel.doubledComputeCount.withLock { $0 } == 0)

    #expect(StaticComputedBodyModel.doubled == 2)
    #expect(StaticComputedBodyModel.doubledComputeCount.withLock { $0 } == 1)

    #expect(StaticComputedBodyModel.doubled == 2)
    #expect(StaticComputedBodyModel.doubledComputeCount.withLock { $0 } == 1)

    StaticComputedBodyModel.count = 3
    #expect(StaticComputedBodyModel.doubledComputeCount.withLock { $0 } == 1)

    #expect(StaticComputedBodyModel.doubled == 6)
    #expect(StaticComputedBodyModel.doubledComputeCount.withLock { $0 } == 2)

    #expect(StaticComputedBodyModel.doubled == 6)
    #expect(StaticComputedBodyModel.doubledComputeCount.withLock { $0 } == 2)
  }

  @Test
  func nestedModelUsesItsOwnTypeAndBothMacroForms() {
    let model = ComputedNamespace.Model()

    #expect(model.total == 3)
    #expect(model.$total === model.$total)
    model.count = 4
    #expect(model.doubled == 8)
    #expect(model.total == 12)
  }
}

private let topLevelComputedBodyComputeCount = AllocatedLock<Int>(initialState: 0)

@GraphStored
private var topLevelComputedBodyCount: Int = 1

@GraphComputed
private var topLevelComputedBodyDoubled: Int {
  topLevelComputedBodyComputeCount.withLock { $0 += 1 }
  return topLevelComputedBodyCount * 2
}

private var topLevelComputedBodyDoubledComputeCount: Int {
  topLevelComputedBodyComputeCount.withLock { $0 }
}

private let nonisolatedTopLevelComputedBodyComputeCount = AllocatedLock<Int>(initialState: 0)

@GraphStored
nonisolated private var nonisolatedTopLevelComputedBodyCount: Int = 1

@GraphComputed
nonisolated private var nonisolatedTopLevelComputedBodyDoubled: Int {
  nonisolatedTopLevelComputedBodyComputeCount.withLock { $0 += 1 }
  return nonisolatedTopLevelComputedBodyCount * 2
}

private var nonisolatedTopLevelComputedBodyDoubledComputeCount: Int {
  nonisolatedTopLevelComputedBodyComputeCount.withLock { $0 }
}

private final class ParityModel {
  @GraphStored var count = 0
  var evaluations = 0
  @GraphComputed var isEven: Bool { count.isMultiple(of: 2) }
  @GraphComputed var label: String {
    evaluations += 1
    return isEven ? "even" : "odd"
  }
}

private enum StaticParity {
  @GraphStored static var count = 0
  static let evaluations = AllocatedLock(initialState: 0)
  @GraphComputed static var isEven: Bool { count.isMultiple(of: 2) }
  @GraphComputed static var label: String {
    evaluations.withLock { $0 += 1 }
    return isEven ? "even" : "odd"
  }
}

private final class ContextModel {
  @GraphStored var context = 2
  @GraphComputed var doubled: Int { context * 2 }

  static let context = 4
  @GraphComputed static var tripled: Int { context * 3 }
}

/// Counts evaluations independently of the tracked source value.
private final class ComputedBodyModel {

  var doubledComputeCount: Int = 0

  @GraphStored
  var count = 1

  @GraphComputed
  var doubled: Int {
    doubledComputeCount += 1
    return count * 2
  }
}

/// Exercises lazy node storage on a namespace without an instance owner.
private enum StaticComputedBodyModel {

  static let doubledComputeCount = AllocatedLock<Int>(initialState: 0)

  @GraphStored
  static var count: Int = 1

  @GraphComputed
  static var doubled: Int {
    doubledComputeCount.withLock { $0 += 1 }
    return count * 2
  }
}

/// Ensures macro expansion resolves the nearest owner when types are nested.
private enum ComputedNamespace {
  final class Model {
    @GraphStored var count: Int = 1
    @GraphComputed(.manual) var doubled: Int

    @GraphComputed var total: Int {
      count + doubled
    }

    init() {
      $doubled = .init { [count = $count] _ in count.wrappedValue * 2 }
    }
  }
}
#endif
