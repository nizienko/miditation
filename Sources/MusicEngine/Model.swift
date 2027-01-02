import Foundation

package let keys = "C C# D D# E F F# G G# A A# B".components(separatedBy: " ")
package let scales = ["Major", "Minor", "Dorian", "Phrygian", "Lydian", "Mixolydian", "Locrian"]
package let macros = ["Energy", "Tension", "Complexity", "Variation", "Density"]
package let ppq = 96

package struct Segment: Codable {
  package var degree: Int
  package var beats: Int
  package var quality: ChordQuality
  package init(_ d: Int, _ b: Int = 4, quality: ChordQuality = .triad) {
    degree = d
    beats = b
    self.quality = quality
  }
  package init(from decoder: Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    degree = try fields.decode(Int.self, forKey: .degree)
    beats = try fields.decode(Int.self, forKey: .beats)
    quality = try fields.decodeIfPresent(ChordQuality.self, forKey: .quality) ?? .triad
  }
}
package struct Context: Equatable {
  package let index, root, remaining: Int
  package let chord, scale: [Int]
  package let name: String
}
package enum Port: String, Codable, CaseIterable {
  case clock, harmony, chord, notes, rhythm, modulation, midi
}
package enum Category: String, CaseIterable {
  case source, generator, processor, modulator, output
}
package struct Interaction: Codable, Equatable {
  package enum Mode: String, Codable, CaseIterable {
    case avoid = "Avoid"
    case complement = "Complement"
  }

  package var source: Int
  package var mode: Mode
  package var amount: Double

  package init(source: Int, mode: Mode, amount: Double = 1) {
    self.source = source
    self.mode = mode
    self.amount = amount
  }
}

package struct Node: Codable, Identifiable {
  package var id: Int
  package var kind: String
  package var x, y: Double
  package var group = 0
  package var interaction: Interaction?
  package var device: Int32?
  package var values: [String: Double] = [:]
  // Reuse the original MIDI Output setting, including patches that omit it.
  package var enabled: Bool {
    get { (values["Enabled"] ?? 1) >= 0.5 }
    set { values["Enabled"] = newValue ? nil : 0 }
  }
  // Missing in older files. Preserve existing modulation sweeps until disconnected.
  var legacyChoices: [String]? = []
  package var links: [String: String] = [:] {
    didSet { legacyChoices?.removeAll { links[$0] == nil && target != $0 } }
  }
  package var target = "" {
    didSet { legacyChoices?.removeAll { links[$0] == nil && target != $0 } }
  }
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
  package var progression = Project.opening + Project.continuation
  package var nodes = [Node("Clock", 0, 35, 55), Node("Harmony", 1, 35, 355)]
  package var edges: [Edge] = []
  package var device: Int32 = 0
  package var mix = Array(repeating: Strip(), count: 16)
  package var global = Dictionary(
    uniqueKeysWithValues: (macros + ["Cohesion"]).map { ($0, $0 == "Tension" ? 0.0 : 0.5) })
  // Not a linkable macro. Older projects retain the original independent voices.
  package var cohesion: Double {
    get { global["Cohesion"] ?? 0 }
    set { global["Cohesion"] = newValue }
  }
  package init() {}
  package var beat: Int { 384 / unit }
  package var bar: Int { beat * beats }
  package var disabledNodes: Set<Int> { Set(nodes.filter { !$0.enabled }.map(\.id)) }
  package var interval: Double { 60 / bpm / 96 }
  package func audible(_ c: Int) -> Bool {
    !mix[c].mute && (mix[c].solo || !mix.contains { $0.solo })
  }
  package var scale: [Int] {
    let pattern = [2, 2, 1, 2, 2, 2, 1]
    let start = [0, 5, 1, 2, 3, 4, 6][mode]
    var scale = [48 + key]
    for i in 0..<14 { scale.append(scale[i] + pattern[(start + i) % 7]) }
    return scale
  }
  package func context(_ tick: Int) -> Context {
    var left = fixed ? tick % bar : tick % (progression.reduce(0) { $0 + $1.beats } * beat)
    var i = 0
    while !fixed && left >= progression[i].beats * beat {
      left -= progression[i].beats * beat
      i += 1
    }
    let scale = self.scale
    let chord = progression[i].quality.chord(scale, degree: progression[i].degree)
    return Context(
      index: i, root: chord.pitches[0], remaining: (fixed ? bar : progression[i].beats * beat) - left,
      chord: chord.pitches, scale: scale, name: chord.name)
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
