#if compiler(>=6.4)
import StateGraph
import Testing

@Suite
struct GraphComputedDeinitTests {
  @Test
  func firstReadInDeinitUsesTheCachedNode() {
    let result = Result()
    var model: Model? = Model(result: result)
    weak let owner = model
    model = nil

    #expect(owner == nil)
    #expect(result.values == [5, 5])
    #expect(result.evaluations == 1)
  }

  @Test
  func deinitRefreshesInvalidatedUpstreamNodes() {
    let result = Result()
    var model: Model? = Model(result: result)
    #expect(model?.total == 5)
    model?.count = 3
    model = nil

    #expect(result.values == [7, 7])
    #expect(result.evaluations == 2)
  }

  @Test
  func deinitReadsStagedValuesWithoutReplacingTheCommittedCache() {
    let result = Result()
    var model: Model? = Model(result: result)
    let node = model!.$total
    #expect(node.wrappedValue == 5)
    withGraphTransaction {
      model?.count = 4
      model = nil
      #expect(result.values == [9, 9])
      // Each transaction read bypasses the committed cache.
      #expect(result.evaluations == 3)
    }
  }

  private final class Result {
    var values: [Int] = []
    var evaluations = 0
  }

  private final class Model {
    let result: Result
    @GraphStored var count = 2
    @GraphComputed var doubled: Int {
      result.evaluations += 1
      return count * 2
    }
    @GraphComputed var total: Int { doubled + 1 }

    init(result: Result) {
      self.result = result
    }

    deinit {
      result.values = [total, total]
    }
  }
}
#endif
