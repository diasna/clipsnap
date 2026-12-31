// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "ClipSnap",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "ClipSnapCore",
            targets: ["ClipSnapCore"]
        ),
        .executable(
            name: "ClipSnap",
            targets: ["ClipSnap"]
        )
    ],
    targets: [
        .target(
            name: "ClipSnapCore",
            path: "Sources/ClipSnapCore"
        ),
        .executableTarget(
            name: "ClipSnap",
            dependencies: ["ClipSnapCore"],
            path: "Sources/ClipSnap",
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("UserNotifications")
            ]
        ),
        .testTarget(
            name: "ClipSnapCoreTests",
            dependencies: ["ClipSnapCore"],
            path: "Tests/ClipSnapCoreTests"
        )
    ]
)
