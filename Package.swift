// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Media",
    platforms: [.macOS("26.0")],
    targets: [
        .target(name: "MediaLibrary"),
        .executableTarget(name: "Media", dependencies: ["MediaLibrary"]),
        .testTarget(name: "MediaLibraryTests", dependencies: ["MediaLibrary"]),
    ],
    swiftLanguageModes: [.v5]
)
