// swift-tools-version:5.9
import PackageDescription

var dependencies: [Package.Dependency] = []
var coreDependencies: [Target.Dependency] = []

// On Apple platforms we use the built-in CryptoKit: no third-party code ships in the app.
// swift-crypto (Apple's open-source copy of the same API) is only for running tests on Linux/CI.
#if os(Linux)
dependencies.append(.package(url: "https://github.com/apple/swift-crypto.git", "3.0.0"..<"4.0.0"))
coreDependencies.append(.product(name: "Crypto", package: "swift-crypto"))
#endif

let package = Package(
    name: "MeshCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "MeshCore", targets: ["MeshCore"])],
    dependencies: dependencies,
    targets: [
        .target(name: "MeshCore", dependencies: coreDependencies),
        .testTarget(name: "MeshCoreTests", dependencies: ["MeshCore"]),
    ]
)
