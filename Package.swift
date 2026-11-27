// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "VoxelCraft",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "VoxelCraft")
    ]
)
