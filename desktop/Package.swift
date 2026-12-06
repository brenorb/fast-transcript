// swift-tools-version: 5.9
import PackageDescription

// The document/search/HTTP layer is also testable without the macOS UI SDK.
var products: [Product] = [.library(name: "FastTranscriptIntelligence", targets: ["FastTranscriptIntelligence"])]
var targets: [Target] = [
    .target(name: "FastTranscriptIntelligence"),
    .testTarget(name: "FastTranscriptIntelligenceTests", dependencies: ["FastTranscriptIntelligence"]),
]
#if os(macOS)
products += [.executable(name: "FastTranscriptApp", targets: ["FastTranscriptApp"])]
targets += [
    .target(name: "FastTranscriptClient"),
    .executableTarget(name: "FastTranscriptApp", dependencies: ["FastTranscriptClient", "FastTranscriptIntelligence"]),
    .testTarget(name: "FastTranscriptClientTests", dependencies: ["FastTranscriptClient"]),
    .testTarget(name: "FastTranscriptAppTests", dependencies: ["FastTranscriptApp"]),
]
#endif

let package = Package(
    name: "FastTranscriptDesktop",
    platforms: [.macOS("14.2")],
    products: products,
    targets: targets
)
