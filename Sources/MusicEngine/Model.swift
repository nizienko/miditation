import Foundation

package let keys = "C C# D D# E F F# G G# A A# B".components(separatedBy: " ")
package let scales = ["Major", "Minor", "Dorian", "Phrygian", "Lydian", "Mixolydian", "Locrian"]
package let macros = ["Energy", "Tension", "Complexity", "Variation", "Density"]
package let ppq = 96

package struct Segment: Codable {
  package var degree: Int
  package var beats: Int
  package init(_ d: Int, _ b: Int = 4) {
    degree = d
    beats = b
  }
}
package struct Context: Equatable {
  package let index, root, remaining: Int
  package let chord, scale: [Int]
  package var name: String {
    keys[root % 12] + (chord[2] - root == 6 ? "°" : chord[1] - root == 3 ? "m" : "")
  }
}
package enum Port: String, Codable, CaseIterable {
  case clock, harmony, chord, notes, rhythm, modulation, midi
}
package enum Category: String, CaseIterable {
  case source, generator, processor, modulator, output
}
package struct Node: Codable, Identifiable {
  package var id: Int
  package var kind: String
  package var x, y: Double
  package var group = 0
  package var device: Int32?
  package var values: [String: Double] = [:]
  package var links: [String: String] = [:]
  package var target = ""
  package init(
    _ kind: String, _ id: Int, _ x: Double = 0, _ y: Double = 0, _ values: [String: Double] = [:]
  ) {
    self.kind = kind
    self.id = id
    self.x = x
    self.y = y
    self.values = values
  }
}
package struct Edge: Codable, Hashable {
  package let from, to: Int
  package let port: Port
  package init(_ from: Int, _ port: Port, _ to: Int) {
    self.from = from
    self.port = port
    self.to = to
  }
}
package struct Strip: Codable {
  package var mute = false, solo = false, volume = 1.0
}
package struct Project: Codable {
  package var version = 1, name = "Untitled", seed = 42
  package var bpm = 132.0, beats = 4, unit = 4, swing = 0.0, sync = false
  package var key = 9, mode = 1, fixed = false
  package var progression = [Segment(0), Segment(5), Segment(2), Segment(6)]
  package var nodes = [Node("Clock", 0, 35, 55), Node("Harmony", 1, 35, 355)]
  package var edges: [Edge] = []
  package var device: Int32 = 0
  package var mix = Array(repeating: Strip(), count: 16)
  package var global = Dictionary(uniqueKeysWithValues: macros.map { ($0, 0.5) })
  package init() {}
  package var beat: Int { 384 / unit }
  package var bar: Int { beat * beats }
  package var interval: Double { 60 / bpm / 96 }
  package func audible(_ c: Int) -> Bool {
    !mix[c].mute && (mix[c].solo || !mix.contains { $0.solo })
  }
  package func context(_ tick: Int) -> Context {
    let pattern = [2, 2, 1, 2, 2, 2, 1]
    let start = [0, 5, 1, 2, 3, 4, 6][mode]
    var scale = [48 + key]
    for i in 0..<14 { scale.append(scale[i] + pattern[(start + i) % 7]) }
    var left = fixed ? tick % bar : tick % (progression.reduce(0) { $0 + $1.beats } * beat)
    var i = 0
    while !fixed && left >= progression[i].beats * beat {
      left -= progression[i].beats * beat
      i += 1
    }
    let d = progression[i].degree
    return Context(
      index: i, root: scale[d], remaining: (fixed ? bar : progression[i].beats * beat) - left,
      chord: [scale[d], scale[d + 2], scale[d + 4]], scale: scale)
  }
}
package enum PatchError: Error, LocalizedError {
  case invalid(String)
  package var errorDescription: String? {
    switch self {
    case .invalid(let s): return s
    }
  }
}
package struct Parameter {
  package var linkable: Bool { !["Channel", "Program", "CC Number", "Enabled"].contains(name) }
  package let name: String, range: ClosedRange<Double>, initial: Double, step: Double,
    choices: [String]
  package init(
    _ name: String, _ initial: Double = 0.5, _ range: ClosedRange<Double> = 0...1,
    _ step: Double = 0.01, _ choices: [String] = []
  ) {
    self.name = name
    self.initial = initial
    self.range = range
    self.step = step
    self.choices = choices
  }
}
