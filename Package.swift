// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NotificationIsland",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "NotificationIsland", targets: ["NotificationIsland"])
    ],
    targets: [
        .executableTarget(name: "NotificationIsland"),
        .testTarget(name: "NotificationIslandTests", dependencies: ["NotificationIsland"])
    ]
)
