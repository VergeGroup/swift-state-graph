import StateGraph
import SwiftJavaJNICore

@_spi(Generated) @_cdecl("JNI_OnLoad")
public func stateGraphOnLoad(_ vm: JavaVMPointer, _ reserved: UnsafeMutableRawPointer?) -> jint {
  JavaVirtualMachine.setSharedJVM(JavaVirtualMachine(adoptingJVM: vm))
  return JNI_VERSION_1_6
}

/// Only this Runnable can cross threads. Its Kotlin implementation posts to the main
/// looper. Never capture the JNI environment of the thread that opened the model.
private final class Invalidation: @unchecked Sendable {
  private let vm: JavaVirtualMachine
  private let callback: jobject
  private let run: jmethodID

  init?(_ env: JNIEnvironment, _ listener: jobject) {
    guard let vm = try? JavaVirtualMachine.shared(),
          let type = env.interface.GetObjectClass(env, listener),
          let run = env.interface.GetMethodID(env, type, "run", "()V"),
          let callback = env.interface.NewGlobalRef(env, listener)
    else { return nil }
    self.vm = vm
    self.callback = callback
    self.run = run
  }

  func post() {
    guard let env = try? vm.environment(asDaemon: true) else { return }
    env.interface.CallVoidMethodA(env, callback, run, nil)
    // A Swift worker has no Java caller to receive an exception.
    if env.interface.ExceptionCheck(env) != 0 {
      env.interface.ExceptionDescribe(env)
      env.interface.ExceptionClear(env)
    }
  }

  deinit {
    if let env = try? vm.environment(asDaemon: true) {
      env.interface.DeleteGlobalRef(env, callback)
    }
  }
}

/// Entry points for generated Swift code. Kotlin owns one retained binding.
/// Access and disposal happen on Android's main thread. A pending graph
/// callback never dereferences the handle.
@_spi(Generated)
public final class AndroidBinding<Model: Sendable, Values: Sendable> {
  let model: Model
  let snapshot: Computed<Values>
  private let subscription: AnyCancellable

  public init(
    _ model: Model,
    project: @escaping @Sendable (Model) -> Values,
    onChange: @escaping @Sendable () -> Void
  ) {
    self.model = model
    // One graph read covers the whole projection, including computed fields.
    let snapshot = Computed<Values> { _ in project(model) }
    self.snapshot = snapshot
    subscription = withGraphTracking {
      // Kotlin also reads synchronously after each edit. Even a change back to
      // the previous Swift value can be new to Compose, so filter there only.
      withGraphTrackingMap(
        { snapshot.wrappedValue },
        filter: PassthroughFilter(),
        initial: false
      ) { _ in onChange() }
    }
  }

  public static func open(
    _ env: JNIEnvironment, _ listener: jobject, _ model: Model,
    project: @escaping @Sendable (Model) -> Values
  ) -> jlong {
    guard let invalidation = Invalidation(env, listener) else { return 0 }
    return AndroidBinding(model, project: project, onChange: invalidation.post).retainedHandle()
  }

  public func retainedHandle() -> jlong {
    jlong(Int(bitPattern: Unmanaged.passRetained(self).toOpaque()))
  }

  public static func model(for handle: jlong) -> Model {
    reference(handle).takeUnretainedValue().model
  }

  public static func read(
    _ handle: jlong, in env: JNIEnvironment, className: String, constructor: String,
    arguments: (Values) -> [jvalue]
  ) -> jobject? {
    guard let type = env.interface.FindClass(env, className),
          let initID = env.interface.GetMethodID(env, type, "<init>", constructor)
    else { return nil }
    let values = reference(handle).takeUnretainedValue().snapshot.wrappedValue
    let args = arguments(values)
    guard env.interface.ExceptionCheck(env) == 0 else { return nil }
    return env.interface.NewObjectA(env, type, initID, args)
  }

  public static func close(_ handle: jlong) {
    let binding = reference(handle).takeRetainedValue()
    binding.subscription.cancel()
  }

  private static func reference(_ handle: jlong) -> Unmanaged<AndroidBinding> {
    Unmanaged.fromOpaque(UnsafeRawPointer(bitPattern: Int(handle))!)
  }
}

/// Keep JNI types and conversions in the Android package. Models only import StateGraph.
@_spi(Generated)
public enum AndroidJNI {
  public typealias Environment = JNIEnvironment
  public typealias Object = jobject

  public static func argument<T: JavaValue>(_ value: T, in env: JNIEnvironment) -> jvalue {
    var result = jvalue()
    result[keyPath: T.jvalueKeyPath] = value.getJNIValue(in: env)
    return result
  }

  // JNI's modified UTF-8 encodes supplementary characters as surrogate pairs.
  // Reading UTF-16 directly preserves emoji and embedded NULs in Kotlin edits.
  public static func string(_ value: jstring, in env: JNIEnvironment) -> String? {
    let count = Int(env.interface.GetStringLength(env, value))
    guard let chars = env.interface.GetStringChars(env, value, nil) else { return nil }
    defer { env.interface.ReleaseStringChars(env, value, chars) }
    return String(decoding: UnsafeBufferPointer(start: chars, count: count), as: UTF16.self)
  }
}
