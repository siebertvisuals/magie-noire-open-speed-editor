// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SpeedToolbox",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SpeedEditorKit", targets: ["SpeedEditorKit"]),
        .library(name: "LightroomKit", targets: ["LightroomKit"]),
        .library(name: "ToolboxCore", targets: ["ToolboxCore"]),
        .executable(name: "speed-toolbox", targets: ["speed-toolbox"]),
        .executable(name: "se-probe", targets: ["se-probe"]),
        .executable(name: "se-lightroom", targets: ["se-lightroom"]),
    ],
    targets: [
        .target(name: "SpeedEditorKit"),
        .target(name: "LightroomKit"),
        .target(name: "ToolboxCore", dependencies: ["SpeedEditorKit", "LightroomKit"]),
        .executableTarget(name: "speed-toolbox", dependencies: ["SpeedEditorKit", "LightroomKit", "ToolboxCore"]),
        .executableTarget(name: "se-probe", dependencies: ["SpeedEditorKit"]),
        .executableTarget(name: "se-lightroom", dependencies: ["SpeedEditorKit", "LightroomKit"]),
        .testTarget(name: "SpeedEditorKitTests", dependencies: ["SpeedEditorKit"]),
        .testTarget(name: "LightroomKitTests", dependencies: ["LightroomKit"]),
        .testTarget(name: "ToolboxCoreTests", dependencies: ["ToolboxCore"]),
    ],
    swiftLanguageModes: [.v5]
)
