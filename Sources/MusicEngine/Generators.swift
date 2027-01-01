import Foundation

package func euclidean(_ step: Int, _ count: Int, _ hits: Int, _ rotation: Int) -> Bool {
  ((step + count - rotation % count) * hits) % count < hits
}
func counterRandom(seed: Int, node: Int, index: Int, stream: Int) -> Double {
  var z = UInt64(truncatingIfNeeded: seed)
  z &+= UInt64(node) &* 0xD1B5_4A32_D192_ED03
  z &+= UInt64(index &* 64 &+ stream) &* 0x9E37_79B9_7F4A_7C15
  z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
  z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
  return Double((z ^ (z >> 31)) >> 11) / 9_007_199_254_740_992
}

extension Frame {
  var step: Int { t / 24 }
  func macro(_ k: String) -> Double { p.global[k]! }
  // Counter-based sequence keeps other parts stable across graph edits.
  func random(_ stream: Int = 0, at index: Int? = nil) -> Double {
    counterRandom(seed: p.seed &+ int("Seed"), node: n.id, index: index ?? t, stream: stream)
  }
  var rhythm: Int? {
    if case .rhythm(let v) = inputs[.rhythm] { return v }
    return nil
  }
  var variation: Double { self["Variation"] * 2 * macro("Variation") }
  var density: Double { self["Density"] * 2 * macro("Density") }
  // MIDI C4 = 60. Harmony builds its scale from C3, before key and degree.
  var octaveBase: Int { 12 * (int("Octave") + 1) }
  func note(_ pitch: Int, _ duration: Int, _ delay: Int = 0, chordRemaining: Int? = nil)
    -> [Port: Signal]
  {
    let velocity = int("Velocity") * (rhythm ?? 100) / 100
    let note = Note(
      pitch: pitch, velocity: liveVelocity(velocity), duration: duration, delay: delay,
      chordRemaining: chordRemaining)
    return [.notes: .notes([note])]
  }
}
extension Parameter {
  static func choice(_ name: String, _ labels: [String], _ index: Int = 0) -> Parameter {
    Parameter(name, Double(index), 0...Double(labels.count - 1), 1, labels)
  }
}
extension Registry {
  mutating func generators() {
    func octave(_ initial: Double) -> Parameter { Parameter("Octave", initial, 0...6, 1) }
    let velocity = Parameter("Velocity", 96, 1...127, 1)
    let chance = Parameter("Probability", 1)
    let variation = Parameter("Variation", 0.12)
    let gate = Parameter("Gate", 0.7, 0.05...1)
    let rotation = Parameter("Rotation", 0, 0...15, 1)
    let seed = Parameter("Seed", 0, 0...9999, 1)
    let rates = Subdivision.rates.map(\.label)
    let inputs: [Port] = [.clock, .rhythm, .modulation]
    blocks["Euclidean Rhythm"] = Block(
      .generator, [.clock, .modulation], [.rhythm],
      [
        .choice("Algorithm", PulseGrid.algorithms),
        Parameter("Steps", 16, 1...64, 1), Parameter("Hits", 5, 0...64, 1),
        Parameter("Rotation", 0, 0...63, 1), chance, velocity,
        seed, .choice("Refresh", ["Static", "1 cycle", "2 cycles", "4 cycles", "8 cycles"]),
      ]
    ) { f, _ in
      guard f.t % 24 == 0 else { return [:] }
      let hit = PulseGrid(f).hit(f.step) && f.random() < f["Probability"]
      return [.rhythm: .rhythm(hit ? f.int("Velocity") : 0)]
    }
    blocks["Drum"] = Block(
      .generator, inputs, [.notes],
      [
        octave(4), .choice("Instrument", ["Kick", "Clap", "Hi-hat", "Percussion"]),
        .choice("Rhythm Pattern", Groove.drums.map(\.name)), rotation, velocity, chance,
        Parameter("Swing", 0), Parameter("Fill Probability", 0.2), variation,
      ]
    ) { f, _ in
      guard f.t % 24 == 0, f.random() < f["Probability"] else { return [:] }
      let i = f.step % 16
      let fill =
        f.t % f.p.bar >= f.p.bar - 96 && (f.t / f.p.bar) % 4 == 3
        && f.random(1) < f["Fill Probability"]
      let extra = f.random(2) < f.variation * 0.18
      let instrument = f.int("Instrument")
      let usual = f.grooveHit || extra || fill
      let hit = f.liveDrumHit(usual, instrument: instrument)
      guard (f.rhythm ?? (hit ? 100 : 0)) > 0 else { return [:] }
      // On electribe each part selects its own oscillator. C4 is the unshifted trigger.
      return f.note(
        f.octaveBase, [16, 12, 5, 9][instrument], i % 2 == 1 ? Int(f["Swing"] * 10) : 0)
    }
    blocks["Bass"] = Block(
      .generator, inputs + [.harmony], [.notes],
      [
        octave(2),
        .choice("Rhythm", Groove.bass.map(\.name)), rotation, .choice("Line", Frame.bassLines),
        Parameter("Density", 1), gate,
        Parameter("Syncopation", 0.1), Parameter("Octave Variation", 0.08), chance, velocity,
      ]
    ) { f, s in
      guard let c = f.context, f.t % 24 == 0, f.random() < f.density, f.random(1) < f["Probability"]
      else { return [:] }
      let usual = f.grooveHit || f.random(2) < f["Syncopation"]
      let hit: Bool
      switch f.mode {
      case .interlude: hit = f.barTick == 0
      case .drop: hit = usual || f.barTick == 0
      default: hit = usual
      }
      guard (f.rhythm ?? (hit ? 100 : 0)) > 0 else { return [:] }
      // Count accepted triggers, not grid slots. Restart on each harmonic boundary.
      let end = Double(f.t + c.remaining)
      s.last = s.time == end ? s.last + 1 : 0
      s.time = end
      let lift = f.random(3) < f["Octave Variation"] ? 12 : 0
      return f.note(
        f.bassPitch(c, attack: s.last) + lift, Int(24 * f["Gate"]), chordRemaining: c.remaining)
    }
    blocks["Arpeggiator"] = Block(
      .generator, [.clock, .chord, .modulation], [.notes],
      [
        octave(3), .choice("Direction", Frame.directions),
        Parameter("Octaves", 2, 1...4, 1), .choice("Rate", rates, 2), gate,
        velocity, chance, variation,
      ]
    ) { f, _ in
      let rate = f.liveArpRate(Subdivision.rates[f.int("Rate")].ticks)
      let phase = f.mode == .interlude || f.mode == .build ? f.barTick : f.t
      guard phase % rate == 0, case .chord(let chord, let remaining) = f.inputs[.chord],
        f.random() < f["Probability"]
      else { return [:] }
      let j = f.t / rate
      // Sort added ninths across octave boundaries and cycle only through playable notes.
      let shift = f.octaveBase - 48
      let pitches = (0..<f.int("Octaves")).flatMap { octave in
        chord.map { $0 + shift + 12 * octave }
      }.filter { $0 <= 127 }.sorted()
      let count = pitches.count
      guard count > 1 else { return [:] }
      var index = f.arpIndex(j, count: count)
      if f.random(2) < f.variation { index = (index + 2) % count }
      return f.note(pitches[index], Int(Double(rate) * f["Gate"]), chordRemaining: remaining)
    }
    blocks["Pad"] = Block(
      .generator, [.clock, .harmony, .modulation], [.notes],
      [
        octave(3), Parameter("Octaves", 0, -2...2, 1),
        .choice(
          "Voicing",
          ["Close", "Open", "First inversion", "Seventh", "Second inversion", "Drop 2", "Wide"]),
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
      case 3 where pitches.count == 3:
        let degree = c.scale.firstIndex(of: c.root) ?? 0
        pitches.append(c.scale[degree + 6] + 12 * f.int("Octaves"))
      case 4:
        pitches[0] += 12
        pitches[1] += 12
      case 5: pitches[pitches.count - 2] -= 12
      case 6:
        pitches[0] -= 12
        pitches[pitches.count - 1] += 12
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
      // Keep voice leading in its original register so it cannot undo the octave shift.
      var shift = f.octaveBase - 48
      // At the MIDI limits move the entire voicing together, including the legacy offset.
      while pitches.min()! + shift < 0 { shift += 12 }
      while pitches.max()! + shift > 127 { shift -= 12 }
      return [
        .notes: .notes(
          pitches.map {
            Note(
              pitch: $0 + shift, velocity: f.int("Velocity"), duration: length,
              chordRemaining: c.remaining)
          })
      ]
    }
    blocks["Melody"] = Block(
      .generator, [.clock, .harmony, .modulation], [.notes],
      [
        octave(4), .choice("Algorithm", Frame.melodies), .choice("Rate", rates, 1),
        Parameter("Range", 18, 7...36, 1), Parameter("Density", 0.52),
        Parameter("Complexity"),
        Parameter("Repetition", 0.7), variation, Parameter("Motif Length", 8, 3...32, 1),
        seed, velocity,
      ]
    ) { f, _ in
      let interlude = f.mode == .interlude
      let rate = interlude ? 24 : Subdivision.rates[f.int("Rate")].ticks
      let density = interlude ? f.density * (f.answering ? 0.5 : 1.8) : f.density
      guard let c = f.context, f.t % rate == 0, f.random() < density else { return [:] }
      let length = f.int("Motif Length")
      let step = f.t / rate
      let phrase = step / length
      let i = step % length
      let repeatPhrase = f.random(4, at: phrase) < f["Repetition"]
      let generation = repeatPhrase ? 0 : phrase
      let useChord = i == 0 || i == length - 1 || f.random(8) >= f.macro("Tension")
      let duration = rate * 3 / 4
      if f.int("Algorithm") != 0 {
        guard
          let pitch = f.contourPitch(
            c, position: i, length: length, generation: generation, useChord: useChord)
        else { return [:] }
        return f.note(pitch, duration, chordRemaining: c.remaining)
      }
      // A bounded scale walk repeats its contour, with phrase inversion and cadences.
      var degree = 0
      for j in 0...i {
        let leap = f.random(5, at: generation * 32 + j) < f["Complexity"] * f.macro("Complexity")
        degree += ((f.random(6, at: generation * 32 + j) < 0.48) ? -1 : 1) * (leap ? 3 : 1)
        degree = max(-5, min(6, degree))
      }
      if phrase % 4 == 3 { degree = -degree }
      if f.random(7) < f.variation { degree += 1 }
      var pitch = useChord ? c.chord[abs(degree) % c.chord.count] + 12 : c.scale[7 + degree]
      let upper = 60 + f.int("Range")
      while pitch < 60 { pitch += 12 }
      while pitch > upper { pitch -= 12 }
      if pitch < 60 {
        // A narrow range may exclude every octave of the selected pitch.
        let tones = useChord ? c.chord : c.scale
        guard
          let replacement = (60...upper).first(where: { candidate in
            tones.contains { $0 % 12 == candidate % 12 }
          })
        else { return [:] }
        pitch = replacement
      }
      return f.note(pitch + f.octaveBase - 60, duration, chordRemaining: c.remaining)
    }
  }
}
