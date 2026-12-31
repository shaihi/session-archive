// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SessionArchive",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "SessionArchive", targets: ["SessionArchive"]),
        .executable(name: "session-archive", targets: ["ArchiveCommand"]),
    ],
    dependencies: [
        .package(url: "https://github.com/facebook/zstd.git", exact: "1.5.7"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", exact: "1.8.2"),
    ],
    targets: [
        .target(name: "ArchiveCore", dependencies: [.product(name: "libzstd", package: "zstd")]),
        .executableTarget(name: "SessionArchive", dependencies: ["ArchiveCore"]),
        .executableTarget(name: "ArchiveCommand", dependencies: [
            "ArchiveCore", .product(name: "ArgumentParser", package: "swift-argument-parser"),
        ]),
        .testTarget(name: "ArchiveCoreTests", dependencies: ["ArchiveCore", "SessionArchive", "ArchiveCommand"]),
    ]
)
