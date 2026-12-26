// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "SoundCanvas",
    platforms: [.macOS("26.0")],
    targets: [
        .target(
            name: "WhisperBridge",
            cSettings: [.unsafeFlags(["-I/opt/homebrew/include"])],
            linkerSettings: [.unsafeFlags(["-L/opt/homebrew/lib"]), .linkedLibrary("whisper"), .linkedLibrary("ggml")]
        ),
        .executableTarget(name: "SoundCanvas", dependencies: ["WhisperBridge"]),
        .testTarget(name: "SoundCanvasTests", dependencies: ["SoundCanvas"])
    ]
)
