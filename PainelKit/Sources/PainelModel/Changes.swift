import Observation

/// O valor atual e cada mudança seguinte. Como `Observations`, mas também em sistemas anteriores ao 26.
@MainActor public func changes<Value: Sendable>(of value: @escaping @MainActor @Sendable () -> Value) -> AsyncStream<Value> {
    let (stream, continuation) = AsyncStream.makeStream(of: Value.self)
    observe(value, continuation)
    return stream
}

@MainActor private func observe<Value: Sendable>(_ value: @escaping @MainActor @Sendable () -> Value, _ continuation: AsyncStream<Value>.Continuation) {
    let current = withObservationTracking(value) {
        // O aviso chega antes de a mudança ficar feita: lê-se de novo a seguir.
        Task { @MainActor in observe(value, continuation) }
    }
    if case .terminated = continuation.yield(current) { return }
}
