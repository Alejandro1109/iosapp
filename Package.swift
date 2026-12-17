// swift-tools-version:5.7
// Solo sirve para probar la logica con `swift test`. La app se genera con project.yml.
import PackageDescription

let package = Package(
    name: "EnfoqueCore",
    platforms: [.macOS(.v12)],
    targets: [
        .target(name: "EnfoqueCore", path: "Sources/Core"),
        .testTarget(name: "EnfoqueCoreTests", dependencies: ["EnfoqueCore"], path: "Tests"),
    ]
)
