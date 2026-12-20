import Foundation
import Observation

/// Whether the app is in the foreground. The core default is always focused;
/// platform adapters (or your own code) call `setFocused(_:)`.
@MainActor
@Observable
public final class FocusManager {
    /// True while the app is in the foreground.
    public private(set) var isFocused: Bool
    @ObservationIgnored private let listeners = ListenerSet<Bool>()

    /// Creates a focus manager.
    public init(isFocused: Bool = true) {
        self.isFocused = isFocused
    }

    /// Sets the focus state; listeners are told only when it changes.
    public func setFocused(_ focused: Bool) {
        guard focused != isFocused else { return }
        isFocused = focused
        listeners.emit(focused)
    }

    /// Calls `listener` on every change of `isFocused`.
    public func subscribe(_ listener: @escaping @MainActor (Bool) -> Void) -> QuerySubscription {
        let id = listeners.add(listener)
        return QuerySubscription { [weak self] in self?.listeners.remove(id) }
    }
}

/// Whether the device has network. The core default is always online;
/// platform adapters (or your own code) call `setOnline(_:)`.
@MainActor
@Observable
public final class OnlineManager {
    /// True while the network is reachable.
    public private(set) var isOnline: Bool
    @ObservationIgnored private let listeners = ListenerSet<Bool>()

    /// Creates an online manager.
    public init(isOnline: Bool = true) {
        self.isOnline = isOnline
    }

    /// Sets the online state; listeners are told only when it changes.
    public func setOnline(_ online: Bool) {
        guard online != isOnline else { return }
        isOnline = online
        listeners.emit(online)
    }

    /// Calls `listener` on every change of `isOnline`.
    public func subscribe(_ listener: @escaping @MainActor (Bool) -> Void) -> QuerySubscription {
        let id = listeners.add(listener)
        return QuerySubscription { [weak self] in self?.listeners.remove(id) }
    }
}
