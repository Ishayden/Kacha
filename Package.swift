// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Kacha",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Kacha", targets: ["Kacha"]),
        .library(name: "KachaCore", targets: ["KachaCore"])
    ],
    targets: [
        .target(
            name: "KachaCore",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("CoreImage"),
                .linkedFramework("Carbon")
            ]
        ),
        .executableTarget(
            name: "Kacha",
            dependencies: ["KachaCore"]
        ),
        .testTarget(
            name: "KachaTests",
            dependencies: ["KachaCore"]
        )
    ]
)
