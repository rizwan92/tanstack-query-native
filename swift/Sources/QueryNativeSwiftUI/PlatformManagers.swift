import Foundation
import Network
import QueryNative

#if canImport(UIKit) && !os(watchOS)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Network reachability from `NWPathMonitor`.
public enum NetworkStatus {
    /// A stream of "is online" values: the current one first, then every change.
    /// The monitor stops when the consuming task ends.
    public static func updates() -> AsyncStream<Bool> {
        let (stream, continuation) = AsyncStream.makeStream(of: Bool.self, bufferingPolicy: .bufferingNewest(1))
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            continuation.yield(path.status == .satisfied)
        }
        continuation.onTermination = { _ in monitor.cancel() }
        monitor.start(queue: DispatchQueue(label: "tanstack-query-native.network"))
        return stream
    }
}

/// Keeps an `OnlineManager` in sync with `NWPathMonitor` until `cancel()` (for UIKit / non-SwiftUI apps).
@MainActor
public final class NetworkOnlineMonitor {
    private var task: Task<Void, Never>?

    /// Starts monitoring and writing into `onlineManager`.
    public init(onlineManager: OnlineManager) {
        task = Task { [onlineManager] in
            for await online in NetworkStatus.updates() {
                onlineManager.setOnline(online)
            }
        }
    }

    /// Stops monitoring.
    public func cancel() {
        task?.cancel()
        task = nil
    }
}

#if (canImport(UIKit) && !os(watchOS)) || canImport(AppKit)
/// Keeps a `FocusManager` in sync with the application's active state until `cancel()`
/// (`UIApplication` / `NSApplication` notifications; for UIKit / AppKit apps).
@MainActor
public final class ApplicationFocusMonitor {
    private var tokens: [any NSObjectProtocol] = []

    /// Starts observing and writing into `focusManager`.
    public init(focusManager: FocusManager) {
        #if canImport(UIKit) && !os(watchOS)
        let active = UIApplication.didBecomeActiveNotification
        let inactive = UIApplication.willResignActiveNotification
        #else
        let active = NSApplication.didBecomeActiveNotification
        let inactive = NSApplication.didResignActiveNotification
        #endif
        let center = NotificationCenter.default
        tokens = [
            center.addObserver(forName: active, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { focusManager.setFocused(true) }
            },
            center.addObserver(forName: inactive, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { focusManager.setFocused(false) }
            },
        ]
    }

    /// Stops observing.
    public func cancel() {
        tokens.forEach { NotificationCenter.default.removeObserver($0) }
        tokens = []
    }
}
#endif
