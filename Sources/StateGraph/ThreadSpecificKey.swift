#if os(Windows)
import WinSDK

/// Each static key owns one pointer per thread. Windows provides an exit
/// callback for fiber-local storage (FLS), which follows the thread when
/// the caller does not switch fibers.
final class ThreadSpecificKey: Sendable {
  typealias Destructor = @convention(c) (UnsafeMutableRawPointer?) -> Void

  private let destroy: Destructor

  init(_ destroy: @escaping Destructor) {
    self.destroy = destroy
  }

  func get() -> UnsafeMutableRawPointer? {
    Table.current?.entries[ObjectIdentifier(self)]?.pointer
  }

  func set(_ pointer: UnsafeMutableRawPointer?) {
    if let pointer {
      let table = Table.current ?? Table.install()
      table.entries[ObjectIdentifier(self)] = (pointer, destroy)
    } else {
      Table.current?.entries.removeValue(forKey: ObjectIdentifier(self))
    }
  }

  // Use a single exit callback. A deinitializer may repopulate a different
  // key whose callback would otherwise have run already. FLS does not give
  // us pthread's repeated destructor passes.
  private final class Table {
    var entries: [ObjectIdentifier: (pointer: UnsafeMutableRawPointer, destroy: Destructor)] = [:]

    private static let index: DWORD = {
      let index = FlsAlloc { Table.drain($0) }
      precondition(index != DWORD.max, "FlsAlloc failed")
      return index
    }()

    static var current: Table? {
      guard let pointer = FlsGetValue(index) else { return nil }
      return Unmanaged<Table>.fromOpaque(pointer).takeUnretainedValue()
    }

    static func install() -> Table {
      let table = Table()
      setCurrent(Unmanaged.passRetained(table).toOpaque())
      return table
    }

    private static func setCurrent(_ pointer: UnsafeMutableRawPointer?) {
      let success = FlsSetValue(index, pointer)
      precondition(success, "FlsSetValue failed")
    }

    private static func drain(_ pointer: UnsafeMutableRawPointer?) {
      guard let pointer else { return }
      let table = Unmanaged<Table>.fromOpaque(pointer).takeRetainedValue()
      // DeleteFiber can also run this callback on behalf of another fiber.
      let previous = FlsGetValue(index)
      setCurrent(pointer)
      // Remove before calling out, just as pthread does. No dictionary
      // access may span a destructor, including one that installs new keys.
      while let (_, entry) = table.entries.popFirst() {
        entry.destroy(entry.pointer)
      }
      setCurrent(previous == pointer ? nil : previous)
    }
  }
}

#else
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Android)
import Android
#endif

/// A process-lifetime key, created once by a static property. A non-nil
/// pointer is owned by the current thread until its destructor runs.
struct ThreadSpecificKey: Sendable {
  // Darwin imports the callback's pointer as non-optional.
  #if canImport(Darwin)
  typealias Destructor = @convention(c) (UnsafeMutableRawPointer) -> Void
  #else
  typealias Destructor = @convention(c) (UnsafeMutableRawPointer?) -> Void
  #endif

  private let key: pthread_key_t

  init(_ destroy: @escaping Destructor) {
    var key = pthread_key_t()
    let result = pthread_key_create(&key, destroy)
    precondition(result == 0, "pthread_key_create failed: \(result)")
    self.key = key
  }

  @inline(__always)
  func get() -> UnsafeMutableRawPointer? {
    pthread_getspecific(key)
  }

  @inline(__always)
  func set(_ pointer: UnsafeMutableRawPointer?) {
    let result = pthread_setspecific(key, pointer)
    precondition(result == 0, "pthread_setspecific failed: \(result)")
  }
}
#endif
