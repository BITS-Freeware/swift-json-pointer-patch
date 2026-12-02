// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "swift-json-pointer-patch",
    platforms: [
        .macOS(.v13),
        .iOS(.v16),
    ],
    products: [
        .library(name: "JSONPatch", targets: ["JSONPatch"]),
    ],
    targets: [
        .target(
            name: "JSONPatch",
            path: "Sources/JSONPatch"
        ),
        .executableTarget(
            name: "JSONPatchBench",
            dependencies: ["JSONPatch"],
            path: "Sources/JSONPatchBench"
        ),
        .testTarget(
            name: "JSONPatchTests",
            dependencies: ["JSONPatch"],
            path: "Tests/JSONPatchTests"
        ),
    ]
)
