#if compiler(>=6.4)
import StateGraph
import Testing

@Suite
struct GraphComputedStaticInheritanceTests {
  @Test
  func baseFirstPreservesTheCallingType() {
    #expect(Base.label == "Base")
    #expect(Child.label == "Child")
    #expect(Leaf.label == "Leaf")
    #expect(Base.$label !== Child.$label)
    #expect(Child.$label !== Leaf.$label)
    #expect(Leaf.$label === Leaf.$label)
  }

  @Test
  func subclassFirstTracksEachTypesOwnDependencies() {
    let child = Child.$doubled
    let base = Base.$doubled
    #expect(child !== base)
    #expect(child.wrappedValue == 6)
    #expect(base.wrappedValue == 2)
    defer { Child.childCount = 3 }
    Child.childCount = 4
    #expect(Child.doubled == 8)
    #expect(Base.doubled == 2)
    #expect(Base.$doubled === base)
    #expect(Child.$doubled === child)
  }

  @Test
  func extensionPreservesTheCallingType() {
    #expect(ExtendedChild.label == "ExtendedChild")
    #expect(ExtendedBase.label == "ExtendedBase")
    #expect(ExtendedChild.$label !== ExtendedBase.$label)
  }

  @Test
  func concurrentFirstReadsShareOneNodePerType() async {
    await withTaskGroup(of: (Int, Computed<Int>).self) { tasks in
      for i in 0..<60 {
        tasks.addTask {
          let types = [Base.self, Child.self, Leaf.self]
          let index = i % types.count
          return (index, types[index].$concurrent)
        }
      }
      var identities = [Int: Set<ObjectIdentifier>]()
      for await (index, node) in tasks {
        identities[index, default: []].insert(ObjectIdentifier(node))
      }
      #expect(identities.count == 3)
      #expect(identities.values.allSatisfy { $0.count == 1 })
      #expect(Set(identities.values.flatMap { $0 }).count == 3)
    }
  }

  private class Base {
    @GraphStored static var count = 1
    class var input: Int { count }

    @GraphComputed static var concurrent: Int { 42 }
    @GraphComputed static var label: String { String(describing: self) }
    @GraphComputed static var doubled: Int { self.input * 2 }
  }

  private class Child: Base {
    @GraphStored static var childCount = 3
    override class var input: Int { childCount }
  }

  private final class Leaf: Child {}
}

private class ExtendedBase {}
private final class ExtendedChild: ExtendedBase {}
extension ExtendedBase {
  @GraphComputed static var label: String { String(describing: self) }
}
#endif
