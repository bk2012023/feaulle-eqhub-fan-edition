// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PhantomStudio",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "PhantomStudio", targets: ["PhantomStudio"])],
    targets: [
        .executableTarget(name: "PhantomStudio", resources: [.process("Resources")]),
        .testTarget(name: "PhantomStudioTests", dependencies: ["PhantomStudio"])
    ]
)
