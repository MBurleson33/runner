// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PaceupWorkout",
    platforms: [.iOS(.v16)],
    products: [
        .library(name: "PaceupWorkout", targets: ["WorkoutPlugin"])
    ],
    dependencies: [
        .package(name: "capacitor-ios", path: "../../ios/App/CapApp-SPM/symlinks/capacitor-ios")
    ],
    targets: [
        .target(
            name: "WorkoutPlugin",
            dependencies: [
                .product(name: "Capacitor", package: "capacitor-ios")
            ],
            path: "ios/Sources/WorkoutPlugin")
    ]
)
