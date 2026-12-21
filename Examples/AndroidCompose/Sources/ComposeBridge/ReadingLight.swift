import StateGraph

/// This is the entire model. It has no Android or JNI dependencies.
public final class ReadingLight: Sendable {
  @GraphStored public var name: String = "Reading light"
  @GraphStored public var isEnabled: Bool = true {
    didSet {
      if oldValue && !isEnabled { cancelFade() }
    }
  }
  @GraphStored public var brightness: Int32 = 72

  @GraphStored private var ticksLeft: Int32 = 0
  private let timer = AllocatedLock<Task<Void, Never>?>(initialState: nil)

  @GraphComputed public var isFading: Bool { ticksLeft > 0 }

  @GraphComputed public var output: Int32 {
    guard isEnabled else { return 0 }
    let level = min(100, max(1, brightness))
    return isFading ? level * ticksLeft / 50 : level
  }

  @GraphComputed public var status: String {
    guard isEnabled else { return "Off" }
    return isFading ? "Fading · \((ticksLeft + 9) / 10)s" : "\(output)%"
  }

  public init() {}

  public func toggleFade() {
    withGraphTransaction {
      guard isEnabled, !isFading else {
        cancelFade()
        return
      }
      ticksLeft = 50
      timer.withLock { task in
        task = Task { [weak self] in
          while !Task.isCancelled {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            self?.tick()
          }
        }
      }
    }
  }

  private func tick() {
    withGraphTransaction {
      guard !Task.isCancelled, isFading else { return }
      if ticksLeft == 1 {
        // The observer cancels the task and clears the countdown in this commit.
        isEnabled = false
      } else {
        ticksLeft -= 1
      }
    }
  }

  private func cancelFade() {
    timer.withLock { task in
      task?.cancel()
      task = nil
    }
    ticksLeft = 0
  }

  deinit { timer.withLock { $0?.cancel() } }
}
