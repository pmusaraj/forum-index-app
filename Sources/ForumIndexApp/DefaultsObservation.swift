import Foundation

final class DefaultsObservation: @unchecked Sendable {
    private let center: NotificationCenter
    private let token: NSObjectProtocol

    init(
        defaults: UserDefaults,
        center: NotificationCenter = .default,
        handler: @escaping @MainActor () -> Void
    ) {
        self.center = center
        self.token = center.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: defaults,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated(handler)
        }
    }

    deinit {
        center.removeObserver(token)
    }
}
