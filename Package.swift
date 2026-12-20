// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "tanstack-query-native",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
        .tvOS(.v17),
        .watchOS(.v10),
        .visionOS(.v1),
    ],
    products: [
        .library(name: "QueryNative", targets: ["QueryNative"]),
        .library(name: "QueryNativeSwiftUI", targets: ["QueryNativeSwiftUI"]),
    ],
    targets: [
        .target(
            name: "QueryNative",
            path: "swift/Sources/QueryNative"
        ),
        .target(
            name: "QueryNativeSwiftUI",
            dependencies: ["QueryNative"],
            path: "swift/Sources/QueryNativeSwiftUI"
        ),
        .testTarget(
            name: "QueryNativeTests",
            dependencies: ["QueryNative"],
            path: "swift/Tests/QueryNativeTests"
        ),
        .testTarget(
            name: "QueryNativeSwiftUITests",
            dependencies: ["QueryNative", "QueryNativeSwiftUI"],
            path: "swift/Tests/QueryNativeSwiftUITests"
        ),
    ],
    swiftLanguageModes: [.v6]
)
