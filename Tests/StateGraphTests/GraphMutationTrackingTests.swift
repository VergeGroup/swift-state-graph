import Observation
import StateGraph
import Testing

@Suite("Graph mutation tracking", .serialized)
struct GraphMutationTrackingTests {

  private enum Failure: Error {
    case rollback
  }

  @Test
  func selectionUsesNodeIdentityAndIncludesObserverWrites() throws {
    let source = Stored(name: "item", wrappedValue: 0)
    let selected = Stored(name: "item", wrappedValue: 0)
    source.onDidSet { _, value in selected.wrappedValue = value }

    var targets = GraphMutationTargets()
    let (_, empty) = withGraphMutationTracking(in: targets) {
      source.wrappedValue = 1
    }
    #expect(empty.isEmpty)
    targets.include(selected)
    targets.include(selected)
    let (_, mutations) = withGraphMutationTracking(in: targets) {
      source.wrappedValue = 2
    }
    #expect(mutations.change(for: source) == nil)
    let change = try #require(mutations.change(for: selected))
    #expect(change.before == 1)
    #expect(change.after == 2)
  }

  @Test
  func recordsOnlyCommittedAssignmentsAcrossSavepoints() throws {
    let page = Stored(wrappedValue: "home")
    let selection = Stored<Int?>(wrappedValue: 7)
    let cancelled = Stored(wrappedValue: 0)
    var targets = GraphMutationTargets()
    targets.include(page)
    targets.include(selection)
    targets.include(cancelled)

    let (result, mutations) = withGraphMutationTracking(in: targets) {
      page.wrappedValue = "search"
      withGraphTransaction {
        page.wrappedValue = "library"
        selection.wrappedValue = nil
      }
      #expect(throws: Failure.self) {
        try withGraphTransaction { () throws(Failure) -> Void in
          page.wrappedValue = "discarded"
          cancelled.wrappedValue = 1
          throw .rollback
        }
      }
      return page.wrappedValue
    }

    #expect(result == "library")
    #expect(!mutations.isEmpty)
    let pageChange = try #require(mutations.change(for: page))
    #expect(pageChange.before == "home")
    #expect(pageChange.after == "library")
    let selectionChange = try #require(mutations.change(for: selection))
    #expect(selectionChange.before == 7)
    #expect(selectionChange.after == nil)
    #expect(mutations.change(for: cancelled) == nil)
  }

  @Test
  func outerFailureRollsBackAndLeavesNoChangesForTheNextTransaction() {
    let node = Stored(wrappedValue: 0)
    var targets = GraphMutationTargets()
    targets.include(node)

    #expect(throws: Failure.self) {
      _ = try withGraphMutationTracking(in: targets) { () throws(Failure) -> Void in
        withGraphTransaction {
          node.wrappedValue = 1
        }
        throw .rollback
      }
    }

    let (result, mutations) = withGraphMutationTracking(in: targets) {
      node.wrappedValue
    }
    #expect(result == 0)
    #expect(mutations.isEmpty)
  }

  @Test
  func recordsWritesEvenWhenNotificationsAreSuppressed() throws {
    let same = Stored(wrappedValue: 0)
    let silent = Stored(wrappedValue: 0, shouldNotify: { _, _ in false })
    var targets = GraphMutationTargets()
    targets.include(same)
    targets.include(silent)

    let (_, mutations) = withGraphMutationTracking(in: targets) {
      same.wrappedValue = 1
      same.wrappedValue = 0
      silent.wrappedValue = 2
    }

    let sameChange = try #require(mutations.change(for: same))
    #expect(sameChange.before == 0)
    #expect(sameChange.after == 0)
    let silentChange = try #require(mutations.change(for: silent))
    #expect(silentChange.before == 0)
    #expect(silentChange.after == 2)
  }

  @Test
  @MainActor
  func coalescesRepeatedWritesAcrossSynchronousObservationBatches() throws {
    let first = Stored(wrappedValue: 0)
    let trigger = Stored(wrappedValue: 0)
    let last = Stored(wrappedValue: 0)
    var targets = GraphMutationTargets()
    targets.include(first)
    targets.include(last)

    withObservationTracking {
      _ = first.wrappedValue
    } onChange: {
      first.wrappedValue = 2
      trigger.wrappedValue = 3
    }
    withObservationTracking {
      _ = trigger.wrappedValue
    } onChange: {
      last.wrappedValue = 4
    }

    let (_, mutations) = withGraphMutationTracking(in: targets) {
      first.wrappedValue = 1
    }
    first.wrappedValue = 5

    let firstChange = try #require(mutations.change(for: first))
    #expect(firstChange.before == 0)
    #expect(firstChange.after == 2)
    #expect(mutations.change(for: trigger) == nil)
    #expect(mutations.change(for: last)?.after == 4)
  }

  @Test
  func targetsAndResultsDoNotRetainNodes() {
    weak var weakNode: Stored<Int>?
    var targets = GraphMutationTargets()
    let mutations: GraphMutationSet
    do {
      let node = Stored(wrappedValue: 0)
      weakNode = node
      targets.include(node)
      mutations = withGraphMutationTracking(in: targets) {
        node.wrappedValue = 1
      }.mutations
      #expect(mutations.change(for: node)?.after == 1)
    }

    withExtendedLifetime((targets, mutations)) {
      #expect(weakNode == nil)
    }
  }

  @Test
  func excludedValuesAreReleasedDuringCommit() {
    final class Token {
      let count: Stored<Int>

      init(count: Stored<Int>) {
        self.count = count
      }

      deinit {
        count.wrappedValue += 1
      }
    }

    let count = Stored(wrappedValue: 0)
    let excluded = Stored<Token?>(wrappedValue: Token(count: count))
    var targets = GraphMutationTargets()
    targets.include(count)

    let (_, mutations) = withGraphMutationTracking(in: targets) {
      excluded.wrappedValue = nil
    }

    #expect(mutations.change(for: excluded) == nil)
    #expect(mutations.change(for: count)?.after == 1)
  }
}
