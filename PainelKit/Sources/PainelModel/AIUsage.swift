import Foundation

/// Quanto se gastou do limite de um serviço de IA, tal como o próprio serviço o disse em `readAt`.
public struct AIUsage: Codable, Sendable, Hashable, Identifiable {
    public enum Service: String, Codable, Sendable, CaseIterable { case claude, codex }

    /// Um limite que se renova: por exemplo, o das 5 horas ou o da semana.
    public struct Window: Codable, Sendable, Hashable {
        public var minutes: Int
        /// De 0 a 1.
        public var used: Double
        public var resetsAt: Date
        public init(minutes: Int, used: Double, resetsAt: Date) {
            self.minutes = minutes; self.used = min(max(used, 0), 1); self.resetsAt = resetsAt
        }

        /// Depois de o limite se renovar, o valor lido já não vale.
        public func used(at now: Date) -> Double { now < resetsAt ? used : 0 }

        /// Quando se chega ao limite, ao ritmo médio desde o início da janela. `nil` se o limite se renovar antes,
        /// ou se ainda houver pouco uso ou pouco tempo para estimar.
        public func limitDate(readAt: Date, now: Date) -> Date? {
            let length = Double(minutes) * 60, elapsed = length - resetsAt.timeIntervalSince(readAt)
            guard now < resetsAt, used >= 0.05, used < 1, elapsed >= length * 0.05 else { return nil }
            let date = readAt.addingTimeInterval((1 - used) * elapsed / used)
            return date > now && date < resetsAt ? date : nil
        }
    }

    public var service: Service
    /// Da janela mais curta para a mais longa.
    public var windows: [Window]
    public var readAt: Date
    public var id: Service { service }
    public init(service: Service, windows: [Window], readAt: Date) {
        self.service = service; self.windows = windows.sorted { $0.minutes < $1.minutes }; self.readAt = readAt
    }
}
