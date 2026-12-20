import Foundation
import Observation
import QueryNative
@testable import QueryNativeSwiftUI
import SwiftUI
import XCTest

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Hosts a SwiftUI view in a real window so `DynamicProperty.update()`, `@State` and Observation work as in an app.
@MainActor
final class ViewHost {
    #if canImport(UIKit)
    private let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
    private let controller: UIHostingController<AnyView>
    #else
    private let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 320, height: 480), styleMask: [.titled], backing: .buffered, defer: false
    )
    private let hosting: NSHostingView<AnyView>
    #endif

    init<V: View>(_ view: V) {
        #if canImport(UIKit)
        controller = UIHostingController(rootView: AnyView(view))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        #else
        hosting = NSHostingView(rootView: AnyView(view))
        hosting.frame = NSRect(x: 0, y: 0, width: 320, height: 480)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.orderFront(nil)
        #endif
        layout()
    }

    /// Replaces the root view.
    func setRoot<V: View>(_ view: V) {
        #if canImport(UIKit)
        controller.rootView = AnyView(view)
        #else
        hosting.rootView = AnyView(view)
        #endif
        layout()
    }

    /// Removes the content (the hosted views go away and their property wrappers are released).
    func unmount() {
        setRoot(EmptyView())
    }

    func layout() {
        #if canImport(UIKit)
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
        #else
        hosting.needsLayout = true
        hosting.layoutSubtreeIfNeeded()
        #endif
    }

    /// Lets queued main-actor work and SwiftUI updates run.
    func render(_ passes: Int = 8) async {
        for _ in 0..<passes {
            await ManualQueryClock.settle(16)
            spinRunLoop()
        }
    }

    /// One pass of the main run loop (SwiftUI commits its updates from run-loop observers).
    private func spinRunLoop() {
        RunLoop.main.run(until: Date())
        layout()
    }

    deinit {
        #if canImport(AppKit) && !canImport(UIKit)
        let window = self.window
        MainActor.assumeIsolated { window.close() }
        #endif
    }
}
