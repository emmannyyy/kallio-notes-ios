// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "XoppKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "XoppCore", targets: ["XoppCore"]),
        .library(name: "XoppRender", targets: ["XoppRender"]),
        .library(name: "XoppLatex", targets: ["XoppLatex"]),
        .library(name: "XoppSync", targets: ["XoppSync"]),
    ],
    dependencies: [
        .package(url: "https://github.com/mgriebling/SwiftMath.git", exact: "1.7.3"),
    ],
    targets: [
        .target(
            name: "XoppCore",
            linkerSettings: [
                .linkedLibrary("z"),
            ]
        ),
        .target(
            name: "XoppRender",
            dependencies: ["XoppCore"]
        ),
        .target(
            name: "XoppLatex",
            dependencies: [
                "XoppCore",
                .product(name: "SwiftMath", package: "SwiftMath"),
            ]
        ),
        .target(
            name: "XoppSync",
            dependencies: ["XoppCore"]
        ),
        .testTarget(
            name: "XoppCoreTests",
            dependencies: ["XoppCore"],
            path: "Tests",
            exclude: ["XoppRenderTests", "XoppLatexTests", "XoppSyncTests"],
            sources: ["XoppCoreTests"],
            resources: [
                .copy("Fixtures"),
            ]
        ),
        .testTarget(
            name: "XoppRenderTests",
            dependencies: ["XoppRender"],
            path: "Tests/XoppRenderTests",
            resources: [
                .copy("Reference"),
            ]
        ),
        .testTarget(
            name: "XoppLatexTests",
            dependencies: ["XoppLatex", "XoppCore"],
            path: "Tests/XoppLatexTests"
        ),
        .testTarget(
            name: "XoppSyncTests",
            dependencies: ["XoppSync", "XoppCore"],
            path: "Tests/XoppSyncTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
