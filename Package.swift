// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ScreenMind",
    defaultLocalization: "zh-Hans",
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
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("Security"),
                .linkedFramework("Speech")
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
            dependencies: ["ScreenMindCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreImage"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .target(
            name: "OCREngine",
            dependencies: ["ScreenMindCore"],
            linkerSettings: [
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreText"),
                .linkedFramework("ImageIO"),
                .linkedFramework("Vision")
            ]
        ),
        .target(
            name: "ClipboardEngine",
            dependencies: ["ScreenMindCore", "ScreenMindStorage", "OCREngine"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ImageIO"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .target(
            name: "AIEngine",
            dependencies: ["ScreenMindCore", "ScreenMindStorage"],
            linkerSettings: [
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("Speech")
            ]
        ),
        .target(
            name: "RecorderEngine",
            dependencies: ["ScreenMindCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreImage"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("ImageIO"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedFramework("VideoToolbox")
            ]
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
            dependencies: ["ScreenMindStorage", "ScreenMindCore"]
        ),
        .testTarget(
            name: "CaptureEngineTests",
            dependencies: ["CaptureEngine", "ScreenMindCore"]
        ),
        .testTarget(
            name: "OCREngineTests",
            dependencies: ["OCREngine", "ScreenMindCore"]
        ),
        .testTarget(
            name: "AIEngineTests",
            dependencies: ["AIEngine", "ScreenMindCore", "ScreenMindStorage"]
        ),
        .testTarget(
            name: "ClipboardEngineTests",
            dependencies: ["ClipboardEngine", "ScreenMindCore", "ScreenMindStorage", "OCREngine"]
        ),
        .testTarget(
            name: "RecorderEngineTests",
            dependencies: ["RecorderEngine", "ScreenMindCore"]
        )
    ]
)
