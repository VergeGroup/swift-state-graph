import Testing
@testable import ComposeBridge

@Suite
struct ComposeBridgeTests {
  private final class Listener: Sendable {}

  @Test
  func closeReleasesTheSwiftModelAndSubscriptionDuringAFade() async throws {
    typealias Binding = ComposeBinding<ReadingLight, String>
    weak var model: ReadingLight?
    weak var handler: Listener?
    let handle: Int64
    do {
      let light = ReadingLight()
      let listener = Listener()
      model = light
      handler = listener
      handle = Binding(light, project: { $0.status }) { [listener] in
        withExtendedLifetime(listener) {}
      }.retainedHandle()
    }

    #expect(handler != nil)
    #expect(model != nil)
    Binding.instance(handle).model.toggleFade()
    #expect(Binding.instance(handle).snapshot.wrappedValue.hasPrefix("Fading"))
    Binding.close(handle)

    // An already admitted tracking pass can finish after cancellation.
    let deadline = ContinuousClock.now + .seconds(2)
    while (handler != nil || model != nil) && ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(handler == nil)
    #expect(model == nil)
  }
}
