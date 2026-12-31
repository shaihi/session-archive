// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SessionArchive",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/facebook/zstd.git", exact: "1.5.7"),
    ],
    targets: [
        .target(name: "ArchiveCore", dependencies: [.product(name: "libzstd", package: "zstd")]),
        .executableTarget(name: "SessionArchive", dependencies: ["ArchiveCore"]),
        .testTarget(name: "ArchiveCoreTests", dependencies: ["ArchiveCore", "SessionArchive"]),
    ]
)
