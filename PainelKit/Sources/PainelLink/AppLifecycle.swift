import Foundation
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// No iPad, fecha a ligação em segundo plano e reabre ao voltar. No Mac, avisa ao acordar.
@MainActor final class AppLifecycle {
    private var tokens: [any NSObjectProtocol] = []
    private let center: NotificationCenter

    init(suspend: @escaping @MainActor () -> Void, resume: @escaping @MainActor () -> Void) {
        #if canImport(UIKit)
        center = .default
        observe(UIApplication.didEnterBackgroundNotification, suspend)
        observe(UIApplication.willEnterForegroundNotification, resume)
        #else
        center = NSWorkspace.shared.notificationCenter
        observe(NSWorkspace.willSleepNotification, suspend)
        observe(NSWorkspace.didWakeNotification, resume)
        #endif
    }

    private func observe(_ name: Notification.Name, _ action: @escaping @MainActor () -> Void) {
        tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated(action) })
    }

    isolated deinit { tokens.forEach(center.removeObserver) }
}
