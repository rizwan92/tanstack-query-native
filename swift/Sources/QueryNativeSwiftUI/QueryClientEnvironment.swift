import QueryNative
import SwiftUI

extension EnvironmentValues {
    /// The `QueryClient` used by `@Query`, `@InfiniteQuery` and `@Mutation`. Set it with `.queryClient(_:)`.
    @Entry public var queryClient: QueryClient? = nil
}

extension View {
    /// Provides `client` to `@Query`, `@InfiniteQuery` and `@Mutation` below this view.
    /// With `wirePlatform` (default true) it also drives the client's focus manager from `scenePhase`
    /// and its online manager from `NWPathMonitor` while this view is on screen.
    public func queryClient(_ client: QueryClient, wirePlatform: Bool = true) -> some View {
        modifier(QueryClientModifier(client: client, wirePlatform: wirePlatform))
    }
}

private struct QueryClientModifier: ViewModifier {
    let client: QueryClient
    let wirePlatform: Bool
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .environment(\.queryClient, client)
            .onChange(of: scenePhase, initial: false) { _, phase in
                guard wirePlatform else { return }
                client.focusManager.setFocused(phase == .active)
            }
            .task(id: wirePlatform) {
                guard wirePlatform else { return }
                for await online in NetworkStatus.updates() {
                    client.onlineManager.setOnline(online)
                }
            }
    }
}

@MainActor
func requireClient(_ client: QueryClient?) -> QueryClient {
    guard let client else {
        preconditionFailure("No QueryClient in the environment. Add .queryClient(client) above this view.")
    }
    return client
}
