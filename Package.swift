// swift-tools-version: 5.9
import PackageDescription

var targets: [Target] = [
  .target(name: "MusicEngine"),
  .target(name: "PatchKit", dependencies: ["MusicEngine"]),
  .testTarget(name: "PatchKitTests", dependencies: ["PatchKit", "MusicEngine"]),
  .executableTarget(name: "Render", dependencies: ["MusicEngine"]),
  .testTarget(name: "MusicEngineTests", dependencies: ["MusicEngine"]),
]
#if os(macOS)
  targets.append(.executableTarget(name: "Miditation", dependencies: ["MusicEngine", "PatchKit"]))
  targets.append(
    .testTarget(name: "MiditationTests", dependencies: ["Miditation", "MusicEngine", "PatchKit"]))
#endif
let package = Package(name: "Miditation", platforms: [.macOS(.v14)], targets: targets)
