import Foundation

package func waveform(_ shape: Int, phase: Double, random: Double) -> Double {
  let x = phase - floor(phase)
  switch shape {
  case 0: return sin(2 * Double.pi * x)
  case 1: return 1 - 4 * abs(x - 0.5)
  case 2: return x < 0.5 ? 1 : -1
  case 3: return 2 * x - 1
  default: return 2 * random - 1
  }
}
extension Registry {
  mutating func modulation() {
    blocks["LFO"] = Block(
      .modulator, [.clock], [.modulation],
      [
        .choice("Waveform", ["Sine", "Triangle", "Square", "Saw", "Random"]),
        Parameter("Rate", 0.125, 0.025...8, 0.025), Parameter("Depth", 0.8), Parameter("Offset"),
        Parameter("BPM Sync", 1, 0...1, 1),
      ]
    ) { f, s in
      let raw = waveform(f.int("Waveform"), phase: s.phase, random: f.random(at: Int(s.phase)))
      s.phase += f["Rate"] * (f.int("BPM Sync") == 1 ? 1.0 / 96 : f.p.interval)
      return [.modulation: .modulation(max(0, min(1, f["Offset"] + 0.5 * raw * f["Depth"])))]
    }
    blocks["MIDI CC Output"] = Block(
      .output, [.modulation], [.midi],
      [
        Parameter("Channel", 1, 1...16, 1), Parameter("CC Number", 74, 0...127, 1),
        Parameter("Minimum", 30, 0...127, 1), Parameter("Maximum", 104, 0...127, 1),
        Parameter("Update Rate", 20, 1...40, 1),
      ]
    ) { f, s in
      let c = f.int("Channel") - 1
      guard f.p.audible(c), case .modulation(let x) = f.inputs[.modulation],
        f.seconds - s.time >= 1 / f["Update Rate"]
      else { return [:] }
      let v = Int((f["Minimum"] + (f["Maximum"] - f["Minimum"]) * x).rounded())
      let cc = f.int("CC Number")
      guard s.last != v + cc * 128 else { return [:] }
      s.time = f.seconds
      s.last = v + cc * 128
      return [.midi: .midi([Message(f.device, f.n.id, [176 + c, cc, v])])]
    }
  }
}

// DIN MIDI carries 3125 bytes/s. Reserve capacity for releases, clock and bursts.
struct Budget {
  var credit = 192.0
  var time = 0.0
  mutating func allow(_ m: Message, at seconds: Double) -> Bool {
    credit = min(192, credit + 2400 * (seconds - time))
    time = seconds
    let cost = m.duration > 0 ? 6.0 : Double(m.bytes.count)
    guard credit >= cost else { return false }
    credit -= cost
    return true
  }
}
