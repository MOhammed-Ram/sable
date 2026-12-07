// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Sable",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Sable", targets: ["Sable"])
    ],
    targets: [
        .executableTarget(
            name: "Sable",
            path: "Sources/Sable",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "SableTests",
            dependencies: ["Sable"],
            path: "Tests/SableTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
