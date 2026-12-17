import Foundation
import Testing
@testable import StateGraph

@Suite("@GraphStored property observers")
struct GraphStoredDidSetTests {

  @Test func didSet_runs_after_assignment_with_old_value() {
    final class Model {
      @GraphStored
      var count: Int = 0 {
        didSet {
          history.append((oldValue, count))
        }
      }

      var history: [(Int, Int)] = []
    }

    let model = Model()

    model.count = 1
    model.count = 3

    #expect(model.history.count == 2)
    #expect(model.history[0].0 == 0)
    #expect(model.history[0].1 == 1)
    #expect(model.history[1].0 == 1)
    #expect(model.history[1].1 == 3)
  }

  @Test func didSet_uses_custom_old_value_name() {
    final class Model {
      @GraphStored
      var count: Int = 10 {
        didSet(previousValue) {
          history.append((previousValue, count))
        }
      }

      var history: [(Int, Int)] = []
    }

    let model = Model()

    model.count = 12

    #expect(model.history.count == 1)
    #expect(model.history[0].0 == 10)
    #expect(model.history[0].1 == 12)
  }

  @Test func didSet_stored_mutation_joins_transaction_and_rolls_back() {
    enum TestError: Error {
      case rollback
    }

    final class Model {
      @GraphStored
      var source: Int = 0 {
        didSet {
          derived += source - oldValue
        }
      }

      @GraphStored
      var derived: Int = 0
    }

    let model = Model()
    var didRollBack = false

    do {
      try withGraphTransaction { () throws(TestError) -> Void in
        model.source = 2
        model.source = 5

        #expect(model.source == 5)
        #expect(model.derived == 5)

        throw .rollback
      }
    } catch {
      didRollBack = true
      // Both GraphStored assignments are staged in the same transaction.
    }

    #expect(didRollBack)
    #expect(model.source == 0)
    #expect(model.derived == 0)
  }

  @Test func didSet_and_onDidSet_share_transaction_assignment_semantics() {
    final class Model {
      @GraphStored
      var count: Int = 0 {
        didSet {
          propertyObserverEvents.append("\(oldValue)->\(count)")
        }
      }

      var propertyObserverEvents: [String] = []
    }

    let model = Model()
    var nodeObserverEvents: [String] = []
    model.$count.onDidSet { oldValue, newValue in
      nodeObserverEvents.append("\(oldValue)->\(newValue)")
    }

    withGraphTransaction {
      model.count = 1
      model.count = 1
      model.count = 3
    }

    #expect(model.propertyObserverEvents == ["0->1", "1->1", "1->3"])
    #expect(nodeObserverEvents == model.propertyObserverEvents)
  }

  @Test func nested_rollback_restores_observer_mutations_without_replaying_observers() {
    /// A source and derived value whose assignment history is an external side effect.
    final class Model {
      @GraphStored
      var source: Int = 0 {
        didSet {
          derived += source - oldValue
          propertyObserverEvents.append("\(oldValue)->\(source)")
        }
      }

      @GraphStored
      var derived: Int = 0

      @GraphStored
      var nodeDerived: Int = 0

      var propertyObserverEvents: [String] = []
    }

    /// Requests rollback of the inner assignment while allowing its parent to continue.
    enum TestError: Error {
      case rollback
    }

    let model = Model()
    var nodeObserverEvents: [String] = []
    model.$source.onDidSet { [weak model] oldValue, newValue in
      nodeObserverEvents.append("\(oldValue)->\(newValue)")
      if let model {
        model.nodeDerived += newValue - oldValue
      }
    }

    withGraphTransaction {
      model.source = 1

      #expect(throws: TestError.self) {
        try withGraphTransaction { () throws(TestError) -> Void in
          model.source = 2
          #expect(model.derived == 2)
          #expect(model.nodeDerived == 2)
          throw .rollback
        }
      }

      #expect(model.source == 1)
      #expect(model.derived == 1)
      #expect(model.nodeDerived == 1)
      #expect(model.propertyObserverEvents == ["0->1", "1->2"])
      #expect(nodeObserverEvents == model.propertyObserverEvents)

      model.source = 3
    }

    #expect(model.source == 3)
    #expect(model.derived == 3)
    #expect(model.nodeDerived == 3)
    #expect(model.propertyObserverEvents == ["0->1", "1->2", "1->3"])
    #expect(nodeObserverEvents == model.propertyObserverEvents)
  }

  @Test func didSet_runs_with_graphUserDefault() {
    // Keep first access to this preferences domain local to this test. Concurrent
    // first reads of UserDefaults.standard can miss a write on swift-corelibs-foundation.
    final class Settings {
      static let suiteName = "GraphStoredDidSetTests." + UUID().uuidString

      @GraphUserDefault("username", suiteName: Settings.suiteName)
      var username: String = "anonymous" {
        didSet {
          history.append((oldValue, username))
        }
      }

      var history: [(String, String)] = []
    }

    let defaults = UserDefaults(suiteName: Settings.suiteName)!
    defaults.removeObject(forKey: "username")
    defer { defaults.removeObject(forKey: "username") }
    let settings = Settings()

    settings.username = "blob"

    #expect(settings.history.count == 1)
    #expect(settings.history[0].0 == "anonymous")
    #expect(settings.history[0].1 == "blob")
  }

  @Test func willSet_runs_before_assignment_with_new_value() {
    final class Model {
      @GraphStored
      var count: Int = 0 {
        willSet {
          history.append((count, newValue))
        }
      }

      var history: [(Int, Int)] = []
    }

    let model = Model()

    model.count = 2

    #expect(model.history.count == 1)
    #expect(model.history[0].0 == 0)
    #expect(model.history[0].1 == 2)
    #expect(model.count == 2)
  }

  @Test func willSet_uses_custom_new_value_name() {
    final class Model {
      @GraphStored
      var count: Int = 5 {
        willSet(nextValue) {
          history.append((count, nextValue))
        }
      }

      var history: [(Int, Int)] = []
    }

    let model = Model()

    model.count = 8

    #expect(model.history.count == 1)
    #expect(model.history[0].0 == 5)
    #expect(model.history[0].1 == 8)
    #expect(model.count == 8)
  }

  @Test func willSet_and_didSet_run_in_observer_order() {
    final class Model {
      @GraphStored
      var count: Int = 0 {
        willSet {
          history.append(("will", count, newValue))
        }
        didSet {
          history.append(("did", oldValue, count))
        }
      }

      var history: [(String, Int, Int)] = []
    }

    let model = Model()

    model.count = 4

    #expect(model.history.count == 2)
    #expect(model.history[0].0 == "will")
    #expect(model.history[0].1 == 0)
    #expect(model.history[0].2 == 4)
    #expect(model.history[1].0 == "did")
    #expect(model.history[1].1 == 0)
    #expect(model.history[1].2 == 4)
  }

  @Test func willSet_runs_with_graphUserDefault() {
    // Keep first access to this preferences domain local to this test. Concurrent
    // first reads of UserDefaults.standard can miss a write on swift-corelibs-foundation.
    final class Settings {
      static let suiteName = "GraphStoredWillSetTests." + UUID().uuidString

      @GraphUserDefault("username", suiteName: Settings.suiteName)
      var username: String = "anonymous" {
        willSet {
          history.append((username, newValue))
        }
      }

      var history: [(String, String)] = []
    }

    let defaults = UserDefaults(suiteName: Settings.suiteName)!
    defaults.removeObject(forKey: "username")
    defer { defaults.removeObject(forKey: "username") }
    let settings = Settings()

    settings.username = "blob"

    #expect(settings.history.count == 1)
    #expect(settings.history[0].0 == "anonymous")
    #expect(settings.history[0].1 == "blob")
  }
}
