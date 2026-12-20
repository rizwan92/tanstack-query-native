import Foundation
import Observation

/// An event source for a manager (W3-11): it receives the setter (`setFocused` / `setOnline`), starts
/// listening to the platform, and returns a cleanup that stops it (or nil when there is nothing to stop).
public typealias ManagerEventSetup = @MainActor (
    _ setValue: @escaping @MainActor @Sendable (Bool) -> Void
) -> (@MainActor () -> Void)?

/// Shared event-source handling for `FocusManager` and `OnlineManager` (W3-11).
@MainActor
final class ManagerEventSource {
    private var setup: ManagerEventSetup?
    private var cleanup: (@MainActor () -> Void)?
    private var isInstalled = false

    /// Replaces the setup: the previous cleanup runs, then the new setup runs at once.
    func set(_ setup: @escaping ManagerEventSetup, setValue: @escaping @MainActor @Sendable (Bool) -> Void) {
        self.setup = setup
        uninstall()
        install(setValue: setValue)
    }

    /// First listener: runs the setup again if its cleanup ran.
    func ensureInstalled(setValue: @escaping @MainActor @Sendable (Bool) -> Void) {
        guard !isInstalled else { return }
        install(setValue: setValue)
    }

    /// Last listener left: runs the cleanup; the setup is kept for the next listener.
    func uninstall() {
        guard isInstalled else { return }
        isInstalled = false
        let cleanup = self.cleanup
        self.cleanup = nil
        cleanup?()
    }

    private func install(setValue: @escaping @MainActor @Sendable (Bool) -> Void) {
        guard let setup else { return }
        isInstalled = true
        cleanup = setup(setValue)
    }
}

/// Whether the app is in the foreground. The core default is always focused;
/// platform adapters (or your own code) call `setFocused(_:)`, or install a source with `setEventListener(_:)`.
@MainActor
@Observable
public final class FocusManager: Subscribable<Bool> {
    /// True while the app is in the foreground.
    public private(set) var isFocused: Bool
    @ObservationIgnored private let source = ManagerEventSource()

    /// Creates a focus manager.
    public init(isFocused: Bool = true) {
        self.isFocused = isFocused
        super.init()
    }

    /// Sets the focus state; listeners are told only when it changes.
    public func setFocused(_ focused: Bool) {
        guard focused != isFocused else { return }
        isFocused = focused
        notifyListeners(focused)
    }

    /// W3-11: installs an event source. `setup(setFocused)` runs at once (the previous source's cleanup runs
    /// first), its cleanup runs when the last listener leaves, and it runs again for the next first listener.
    public func setEventListener(_ setup: @escaping ManagerEventSetup) {
        source.set(setup, setValue: setter)
    }

    /// Runs the event source again if its cleanup ran.
    public override func onSubscribe() {
        source.ensureInstalled(setValue: setter)
    }

    /// Runs the event source's cleanup when the last listener leaves.
    public override func onUnsubscribe() {
        if !hasListeners { source.uninstall() }
    }

    private var setter: @MainActor @Sendable (Bool) -> Void {
        { [weak self] value in self?.setFocused(value) }
    }
}

/// Whether the device has network. The core default is always online;
/// platform adapters (or your own code) call `setOnline(_:)`, or install a source with `setEventListener(_:)`.
@MainActor
@Observable
public final class OnlineManager: Subscribable<Bool> {
    /// True while the network is reachable.
    public private(set) var isOnline: Bool
    @ObservationIgnored private let source = ManagerEventSource()

    /// Creates an online manager.
    public init(isOnline: Bool = true) {
        self.isOnline = isOnline
        super.init()
    }

    /// Sets the online state; listeners are told only when it changes.
    public func setOnline(_ online: Bool) {
        guard online != isOnline else { return }
        isOnline = online
        notifyListeners(online)
    }

    /// W3-11: installs an event source. `setup(setOnline)` runs at once (the previous source's cleanup runs
    /// first), its cleanup runs when the last listener leaves, and it runs again for the next first listener.
    public func setEventListener(_ setup: @escaping ManagerEventSetup) {
        source.set(setup, setValue: setter)
    }

    /// Runs the event source again if its cleanup ran.
    public override func onSubscribe() {
        source.ensureInstalled(setValue: setter)
    }

    /// Runs the event source's cleanup when the last listener leaves.
    public override func onUnsubscribe() {
        if !hasListeners { source.uninstall() }
    }

    private var setter: @MainActor @Sendable (Bool) -> Void {
        { [weak self] value in self?.setOnline(value) }
    }
}
