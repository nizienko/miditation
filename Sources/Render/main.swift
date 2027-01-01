import Foundation
import MusicEngine

let args = CommandLine.arguments
let directory = URL(fileURLWithPath: args.count > 1 ? args[1] : "dist/Demos")
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
let bars = args.count > 2 ? Int(args[2]) ?? 16 : 16
for i in Project.styles.indices {
  let p = Project.demo(i)
  let target = directory.appendingPathComponent(p.name)
  try p.json().write(to: target.appendingPathExtension("json"), options: .atomic)
  try p.midi(bars: bars).write(to: target.appendingPathExtension("mid"), options: .atomic)
  print("Rendered \(p.name) · \(bars) bars")
}
