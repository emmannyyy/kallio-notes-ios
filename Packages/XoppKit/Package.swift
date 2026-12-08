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
        .library(name: "XoppFind", targets: ["XoppFind"]),
        .library(name: "KallioEditor", targets: ["KallioEditor"]),
        .library(name: "KallioKit", targets: ["KallioKit"]),
        .library(name: "XoppKallio", targets: ["XoppKallio"]),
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
            dependencies: ["XoppCore", "XoppLatex"]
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
            dependencies: ["XoppCore", "KallioKit"]
        ),
        .target(
            name: "XoppFind",
            dependencies: ["XoppCore", "XoppRender"]
        ),
        // Platform-neutral editor logic shared by the iPad and Mac apps.
        .target(
            name: "KallioEditor",
            dependencies: ["XoppCore", "XoppRender"]
        ),
        .testTarget(
            name: "KallioEditorTests",
            dependencies: ["KallioEditor", "XoppCore", "XoppRender"],
            path: "Tests/KallioEditorTests"
        ),
        // The .kallio notebook format (kallio-qa/specs/kallio-format.md). Foundation + zlib only.
        .target(
            name: "KallioKit",
            linkerSettings: [
                .linkedLibrary("z"),
            ]
        ),
        .testTarget(
            name: "XoppCoreTests",
            // XoppRender is for FixtureGenerator's reference renders.
            dependencies: ["XoppCore", "XoppRender"],
            path: "Tests",
            exclude: ["XoppRenderTests", "XoppLatexTests", "XoppSyncTests", "XoppFindTests", "KallioKitTests", "KallioEditorTests", "XoppKallioTests"],
            sources: ["XoppCoreTests"],
            resources: [
                .copy("Fixtures"),
            ]
        ),
        .testTarget(
            name: "XoppRenderTests",
            dependencies: ["XoppRender", "XoppLatex"],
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
            dependencies: ["XoppSync", "XoppCore", "XoppKallio"],
            path: "Tests/XoppSyncTests"
        ),
        .testTarget(
            name: "XoppFindTests",
            dependencies: ["XoppFind", "XoppCore", "XoppRender"],
            path: "Tests/XoppFindTests",
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "KallioKitTests",
            dependencies: ["KallioKit"],
            path: "Tests/KallioKitTests"
        ),
        // `XoppDocument` ⇄ `.kallio`: open, save, convert and compact.
        .target(
            name: "XoppKallio",
            dependencies: ["XoppCore", "KallioKit"]
        ),
        .testTarget(
            name: "XoppKallioTests",
            dependencies: ["XoppKallio", "XoppCore", "KallioKit", "XoppRender", "XoppLatex", "XoppSync"],
            path: "Tests/XoppKallioTests",
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v5]
)
