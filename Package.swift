// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ScreenMind",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "ScreenMind", targets: ["ScreenMindApp"]),
        .library(name: "ScreenMindCore", targets: ["ScreenMindCore"]),
        .library(name: "ScreenMindStorage", targets: ["ScreenMindStorage"]),
        .library(name: "CaptureEngine", targets: ["CaptureEngine"]),
        .library(name: "OCREngine", targets: ["OCREngine"]),
        .library(name: "ClipboardEngine", targets: ["ClipboardEngine"]),
        .library(name: "AIEngine", targets: ["AIEngine"]),
        .library(name: "RecorderEngine", targets: ["RecorderEngine"])
    ],
    targets: [
        .target(
            name: "ScreenMindCore",
            linkerSettings: [
                .linkedFramework("ApplicationServices"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("Security")
            ]
        ),
        .target(
            name: "ScreenMindStorage",
            dependencies: ["ScreenMindCore"],
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .target(
            name: "CaptureEngine",
            dependencies: ["ScreenMindCore"]
        ),
        .target(
            name: "OCREngine",
            dependencies: ["ScreenMindCore"]
        ),
        .target(
            name: "ClipboardEngine",
            dependencies: ["ScreenMindCore", "ScreenMindStorage", "OCREngine"]
        ),
        .target(
            name: "AIEngine",
            dependencies: ["ScreenMindCore", "ScreenMindStorage"]
        ),
        .target(
            name: "RecorderEngine",
            dependencies: ["ScreenMindCore"]
        ),
        .executableTarget(
            name: "ScreenMindApp",
            dependencies: [
                "ScreenMindCore",
                "ScreenMindStorage",
                "CaptureEngine",
                "OCREngine",
                "ClipboardEngine",
                "AIEngine",
                "RecorderEngine"
            ]
        ),

        // Tests
        .testTarget(
            name: "ScreenMindCoreTests",
            dependencies: ["ScreenMindCore"]
        ),
        .testTarget(
            name: "ScreenMindStorageTests",
            dependencies: ["ScreenMindStorage"]
        ),
        .testTarget(
            name: "OCREngineTests",
            dependencies: ["OCREngine"]
        ),
        .testTarget(
            name: "AIEngineTests",
            dependencies: ["AIEngine"]
        )
    ]
)
