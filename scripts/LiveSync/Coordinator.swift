import Foundation

// Offline proof of concept for static patches with direct generator → MIDI wiring.
// The first pass collects actual candidates after probability, mute, pitch and velocity
// checks. The replay applies the decision before Scheduler takes ownership of a note.
// A live implementation would buffer candidates for ONE tick in Engine.next().
final class Coordinator {
  private let arpByOutput: [Int: Int]
  private let voices: [Int]
  private var winners = [Int: Int]()
  private var pitches = [Int: Int]()
  private var collecting = true
  private var previousVoicing = [Int: [Int]]()

  init(_ p: Project) {
    let nodes = Dictionary(uniqueKeysWithValues: p.nodes.map { ($0.id, $0) })
    var routes = [Int: Int]()
    for edge in p.edges where edge.port == .notes {
      guard let src = nodes[edge.from], src.enabled, src.kind == "Arpeggiator",
        let dst = nodes[edge.to], dst.enabled, dst.kind == "MIDI Output",
        (dst.values["Velocity Scale"] ?? 1) > 0
      else { continue }
      let channel = Int((dst.values["Channel"] ?? 1).rounded()) - 1
      if p.audible(channel), p.mix[channel].volume > 0 { routes[dst.id] = src.id }
    }
    arpByOutput = routes
    voices = Set(routes.values).sorted()
  }

  func replay() {
    previousVoicing.removeAll()
    collecting = false
  }

  func registry() -> Registry {
    var registry = Registry()
    // Cut clears the gate timer. Keep the voicing as a reference for the next chord.
    let pad = registry.blocks["Pad"]!
    registry.blocks["Pad"] = Block(pad.category, pad.inputs, pad.outputs, pad.params) { f, state in
      if state.pitches.isEmpty, let old = self.previousVoicing[f.n.id] { state.pitches = old }
      let result = pad.render(f, &state)
      if !result.isEmpty { self.previousVoicing[f.n.id] = state.pitches }
      return result
    }
    let arp = registry.blocks["Arpeggiator"]!
    registry.blocks["Arpeggiator"] = Block(arp.category, arp.inputs, arp.outputs, arp.params) {
      f, state in
      guard f.mode == .interlude, let index = self.voices.firstIndex(of: f.n.id) else {
        return arp.render(f, &state)
      }
      let phrase = Frame(
        p: f.p, n: f.n, t: f.t, seconds: f.seconds, inputs: f.inputs,
        values: f.values, section: f.section, alternateArp: index % 2 == 1)
      return arp.render(phrase, &state)
    }
    let output = registry.blocks["MIDI Output"]!
    registry.blocks["MIDI Output"] = Block(
      output.category, output.inputs, output.outputs, output.params
    ) {
      f, state in
      let frame = self.timed(f)
      let result = output.render(frame, &state)
      guard self.voices.count == 2, let voice = self.arpByOutput[f.n.id],
        [.breakdown, .interlude, .build].contains(f.mode), case .midi(let batch) = result[.midi],
        let note = batch.first(where: { $0.duration > 0 })
      else { return result }
      if self.collecting {
        self.propose(f, voice: voice, pitch: Int(note.bytes[1]))
        return result
      }
      guard let winner = self.winners[f.t], winner != voice else { return result }
      // Never discard program or controller changes along with a rejected attack.
      return [.midi: .midi(batch.filter { $0.duration == 0 })]
    }
    return registry
  }

  private func propose(_ f: Frame, voice: Int, pitch: Int) {
    guard let first = winners[f.t] else {
      winners[f.t] = voice
      pitches[f.t] = pitch
      return
    }
    guard first != voice else { return }
    // Keep distinct chord tones together on Build downbeats.
    if f.mode == .build && f.barTick == 0 && pitches[f.t] != pitch {
      winners[f.t] = nil
      return
    }
    let second: Bool
    switch f.mode {
    case .interlude: second = !f.answering
    case .breakdown: second = (f.barTick / ppq) % 2 == 1
    default:
      let spacing = f.liveArpRate(24)
      second = (f.barTick / spacing) % 2 == 1
    }
    winners[f.t] = voices[second ? 1 : 0]
  }

  private func timed(_ f: Frame) -> Frame {
    guard f.section != nil, case .notes(var notes) = f.inputs[.notes] else { return f }
    // Anchor the bar and interpolate the two halves of each swung sixteenth.
    // The global swing is then zeroed in this frame so it is applied only once.
    var p = f.p
    let peak = Int(p.swing * 12)
    p.swing = 0
    let phase = f.barTick % 48
    let shift = peak * min(phase, 48 - phase) / 24
    for i in notes.indices {
      notes[i].delay = f.barTick == 0 ? 0 : notes[i].delay + shift
    }
    var inputs = f.inputs
    inputs[.notes] = .notes(notes)
    return Frame(
      p: p, n: f.n, t: f.t, seconds: f.seconds, inputs: inputs, values: f.values,
      section: f.section, alternateArp: f.alternateArp)
  }
}
