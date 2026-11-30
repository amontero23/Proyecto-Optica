// swift-tools-version:5.9
import PackageDescription

// Núcleo de cálculo sin dependencias de frameworks de Apple (solo Foundation),
// para poder probarlo con `swift test` en macOS, Linux o Windows.
let package = Package(
    name: "MedicionCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "MedicionCore", targets: ["MedicionCore"])
    ],
    targets: [
        .target(name: "MedicionCore"),
        .testTarget(name: "MedicionCoreTests", dependencies: ["MedicionCore"])
    ]
)
