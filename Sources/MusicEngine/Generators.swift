import Foundation

package func euclidean(_ step: Int, _ count: Int, _ hits: Int, _ rotation: Int) -> Bool {
  ((step + count - rotation % count) * hits) % count < hits
}
extension Frame {
  var step: Int { t / 24 }
  func macro(_ k: String) -> Double { p.global[k]! }
  // Counter-based sequence keeps other parts stable across graph edits.
  func random(_ stream: Int = 0, at index: Int? = nil) -> Double {
    var z = UInt64(truncatingIfNeeded: p.seed &+ int("Seed"))
    z &+= UInt64(n.id) &* 0xD1B5_4A32_D192_ED03
    z &+= UInt64((index ?? t) &* 64 &+ stream) &* 0x9E37_79B9_7F4A_7C15
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return Double((z ^ (z >> 31)) >> 11) / 9_007_199_254_740_992
  }
  var rhythm: Int? {
    if case .rhythm(let v) = inputs[.rhythm] { return v }
    return nil
  }
  var variation: Double { self["Variation"] * 2 * macro("Variation") }
  var density: Double { self["Density"] * 2 * macro("Density") }
  func note(_ pitch: Int, _ duration: Int, _ delay: Int = 0) -> [Port: Signal] {
    let velocity = int("Velocity") * (rhythm ?? 100) / 100
    return [
      .notes: .notes([Note(pitch: pitch, velocity: velocity, duration: duration, delay: delay)])
    ]
  }
}
extension Parameter {
  static func choice(_ name: String, _ labels: [String], _ index: Int = 0) -> Parameter {
    Parameter(name, Double(index), 0...Double(labels.count - 1), 1, labels)
  }
}
extension Registry {
  mutating func generators() {
    let velocity = Parameter("Velocity", 96, 1...127, 1)
    let chance = Parameter("Probability", 1)
    let variation = Parameter("Variation", 0.12)
    let gate = Parameter("Gate", 0.7, 0.05...1)
    let rhythm = Parameter.choice(
      "Rhythm Pattern",
      ["Quarter", "Backbeat", "Offbeat", "Eighths", "Broken", "Half time", "Sixteenths"])
    let inputs: [Port] = [.clock, .rhythm, .modulation]
    blocks["Euclidean Rhythm"] = Block(
      .generator, [.clock, .modulation], [.rhythm],
      [
        Parameter("Steps", 16, 1...64, 1), Parameter("Hits", 5, 0...64, 1),
        Parameter("Rotation", 0, 0...63, 1), chance, velocity,
      ]
    ) { f, _ in
      guard f.t % 24 == 0 else { return [:] }
      let hit =
        euclidean(f.step, f.int("Steps"), f.int("Hits"), f.int("Rotation"))
        && f.random() < f["Probability"]
      return [.rhythm: .rhythm(hit ? f.int("Velocity") : 0)]
    }
    blocks["Drum"] = Block(
      .generator, inputs, [.notes],
      [
        .choice("Instrument", ["Kick", "Clap", "Hi-hat", "Percussion"]), rhythm, velocity, chance,
        Parameter("Swing", 0), Parameter("Fill Probability", 0.2), variation,
      ]
    ) { f, _ in
      guard f.t % 24 == 0, f.random() < f["Probability"] else { return [:] }
      let i = f.step % 16
      let patterns = [
        [0, 4, 8, 12], [4, 12], [2, 6, 10, 14], [0, 2, 4, 6, 8, 10, 12, 14], [0, 3, 7, 10, 14], [8],
        Array(0..<16),
      ]
      let fill =
        f.t % f.p.bar >= f.p.bar - 96 && (f.t / f.p.bar) % 4 == 3
        && f.random(1) < f["Fill Probability"]
      let extra = f.random(2) < f.variation * 0.18
      let hit = patterns[f.int("Rhythm Pattern")].contains(i) || extra || fill
      guard (f.rhythm ?? (hit ? 100 : 0)) > 0 else { return [:] }
      // On electribe each part selects its own oscillator. C4 is the unshifted trigger.
      let instrument = f.int("Instrument")
      return f.note(60, [16, 12, 5, 9][instrument], i % 2 == 1 ? Int(f["Swing"] * 10) : 0)
    }
    blocks["Bass"] = Block(
      .generator, inputs + [.harmony], [.notes],
      [
        Parameter("Octave", 2, 0...6, 1),
        .choice("Rhythm", ["Offbeat", "Rolling", "Pulse", "Broken"]), Parameter("Density", 1), gate,
        Parameter("Syncopation", 0.1), Parameter("Octave Variation", 0.08), chance, velocity,
      ]
    ) { f, _ in
      guard let c = f.context, f.t % 24 == 0, f.random() < f.density, f.random(1) < f["Probability"]
      else { return [:] }
      let i = f.step % 4
      let hit = [i == 2, i > 0, i == 0, [1, 3, 6, 7].contains(f.step % 8)][f.int("Rhythm")]
      guard (f.rhythm ?? (hit || f.random(2) < f["Syncopation"] ? 100 : 0)) > 0 else { return [:] }
      let octave = f.int("Octave") + 1 + (f.random(3) < f["Octave Variation"] ? 1 : 0)
      return f.note(c.root % 12 + 12 * octave, Int(24 * f["Gate"]))
    }
    blocks["Arpeggiator"] = Block(
      .generator, [.clock, .chord, .modulation], [.notes],
      [
        .choice("Direction", ["Up", "Down", "Up/Down", "Random"]),
        Parameter("Octaves", 2, 1...4, 1), .choice("Rate", ["1/4", "1/8", "1/16", "1/32"], 2), gate,
        velocity, chance, variation,
      ]
    ) { f, _ in
      let rate = [96, 48, 24, 12][f.int("Rate")]
      guard f.t % rate == 0, case .chord(let chord) = f.inputs[.chord],
        f.random() < f["Probability"]
      else { return [:] }
      let j = f.t / rate
      let count = chord.count * f.int("Octaves")
      let bounce = count - 1 - abs(j % (2 * count - 2) - count + 1)
      var index = [j % count, count - 1 - j % count, bounce, Int(f.random(1) * Double(count))][
        f.int("Direction")]
      if f.random(2) < f.variation { index = (index + 2) % count }
      return f.note(chord[index % 3] + 12 * (index / 3), Int(Double(rate) * f["Gate"]))
    }
    blocks["Pad"] = Block(
      .generator, [.clock, .harmony, .modulation], [.notes],
      [
        Parameter("Octaves", 0, -2...2, 1),
        .choice("Voicing", ["Close", "Open", "First inversion", "Seventh"]),
        Parameter("Note Duration", 4, 0.25...16, 0.25), velocity,
        Parameter("Voice Leading", 1, 0...1, 1),
      ]
    ) { f, s in
      guard let c = f.context else { return [:] }
      let identity = c.root * 128 + c.chord[1] + c.index * 20000
      guard s.last != identity || f.t >= Int(s.time) else { return [:] }
      var pitches = c.chord.map { $0 + 12 * f.int("Octaves") }
      switch f.int("Voicing") {
      case 1: pitches[1] += 12
      case 2: pitches[0] += 12
      case 3:
        let degree = c.scale.firstIndex(of: c.root) ?? 0
        pitches.append(c.scale[degree + 6] + 12 * f.int("Octaves"))
      default: break
      }
      pitches.sort()
      if f.int("Voice Leading") == 1 && !s.pitches.isEmpty {
        let old = s.pitches
        for i in pitches.indices where i < old.count {
          let x = pitches[i]
          let options = [x - 12, x, x + 12].filter {
            $0 >= 24 && $0 <= 108 && (i == 0 || $0 > pitches[i - 1])
          }
          pitches[i] = options.min { abs($0 - old[i]) < abs($1 - old[i]) } ?? x
        }
      }
      let length = min(c.remaining, Int(f["Note Duration"] * Double(f.p.beat)))
      s.time = Double(f.t + length)
      s.last = identity
      s.pitches = pitches
      return [
        .notes: .notes(
          pitches.map { Note(pitch: $0, velocity: f.int("Velocity"), duration: length) })
      ]
    }
    blocks["Melody"] = Block(
      .generator, [.clock, .harmony, .modulation], [.notes],
      [
        Parameter("Range", 18, 7...36, 1), Parameter("Density", 0.52), Parameter("Complexity"),
        Parameter("Repetition", 0.7), variation, Parameter("Motif Length", 8, 3...32, 1),
        Parameter("Seed", 0, 0...9999, 1), velocity,
      ]
    ) { f, _ in
      guard let c = f.context, f.t % 48 == 0, f.random() < f.density else { return [:] }
      let length = f.int("Motif Length")
      let step = f.t / 48
      let phrase = step / length
      let i = step % length
      let repeatPhrase = f.random(4, at: phrase) < f["Repetition"]
      let generation = repeatPhrase ? 0 : phrase
      // A bounded scale walk repeats its contour, with phrase inversion and cadences.
      var degree = 0
      for j in 0...i {
        let leap = f.random(5, at: generation * 32 + j) < f["Complexity"] * f.macro("Complexity")
        degree += ((f.random(6, at: generation * 32 + j) < 0.48) ? -1 : 1) * (leap ? 3 : 1)
        degree = max(-5, min(6, degree))
      }
      if phrase % 4 == 3 { degree = -degree }
      if f.random(7) < f.variation { degree += 1 }
      var pitch = c.scale[7 + degree]
      if i == 0 || i == length - 1 || f.random(8) > f.macro("Tension") {
        pitch = c.chord[(abs(degree) % 3)] + 12
      }
      let upper = 60 + f.int("Range")
      while pitch > upper { pitch -= 12 }
      if pitch < 60 {
        let options = c.scale.filter { (60...upper).contains($0) }
        pitch = options.min { abs($0 - pitch) < abs($1 - pitch) } ?? 60
      }
      return f.note(pitch, 36)
    }
  }
}
