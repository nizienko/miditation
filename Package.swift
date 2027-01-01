// swift-tools-version: 5.9
import PackageDescription

var targets: [Target] = [
  .target(name: "MusicEngine"),
  .executableTarget(name: "Render", dependencies: ["MusicEngine"]),
  .testTarget(name: "MusicEngineTests", dependencies: ["MusicEngine"]),
]
#if os(macOS)
  targets.append(.executableTarget(name: "Miditation", dependencies: ["MusicEngine"]))
#endif
let package = Package(name: "Miditation", platforms: [.macOS(.v14)], targets: targets)
