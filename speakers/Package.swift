// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FastTranscriptSpeakers",
    platforms: [.macOS("14.2")],
    products: [.executable(name: "FastTranscriptSpeakers", targets: ["FastTranscriptSpeakers"])],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git",
                 revision: "6ef369d079500ea3360721cb83a5650e0247d721"),
    ],
    targets: [
        .target(name: "SpeakerProtocol"),
        .executableTarget(name: "FastTranscriptSpeakers", dependencies: [
            "SpeakerProtocol", .product(name: "FluidAudio", package: "FluidAudio"),
        ]),
        .testTarget(name: "SpeakerProtocolTests", dependencies: ["SpeakerProtocol"]),
    ]
)
