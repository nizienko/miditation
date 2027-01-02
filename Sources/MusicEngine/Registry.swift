import Foundation

struct Note {
  var pitch, velocity, duration: Int
  var delay = 0
  var chordRemaining: Int?
}
enum Signal {
  case clock(Int)
  case harmony(Context)
  case chord([Int], remaining: Int)
  case notes([Note])
  case rhythm(Int)
  case modulation(Double)
  case midi([Message])
}
struct Memory {
  var pitches: [Int] = [], last = -1, time = -100.0, value = 0.0, phase = 0.0
}
struct Frame {
  let p: Project, n: Node, t: Int, seconds: Double
  let inputs: [Port: Signal]
  let values: [String: Double]
  let section: LiveSection?
  let alternateArp: Bool
  subscript(_ name: String) -> Double { values[name] ?? 0 }
  func int(_ key: String) -> Int { Int(self[key].rounded()) }
  var context: Context? {
    if case .harmony(let c) = inputs[.harmony] { return c }
    return nil
  }
  var device: Int32 { n.device ?? p.device }
}
struct Block {
  let category: Category, inputs: [Port], outputs: [Port], params: [Parameter]
  let render: (Frame, inout Memory) -> [Port: Signal]
  init(
    _ category: Category, _ inputs: [Port], _ outputs: [Port], _ params: [Parameter] = [],
    _ render: @escaping (Frame, inout Memory) -> [Port: Signal]
  ) {
    self.category = category
    self.inputs = inputs
    self.outputs = outputs
    self.params = params
    self.render = render
  }
}
package struct Registry {
  var blocks: [String: Block] = [:]
  package func category(_ k: String) -> Category { blocks[k]!.category }
  package func inputs(_ k: String) -> [Port] { blocks[k]!.inputs }
  package func outputs(_ k: String) -> [Port] { blocks[k]!.outputs }
  package func params(_ k: String) -> [Parameter] { blocks[k]!.params }
  package func isVoice(_ kind: String) -> Bool {
    blocks[kind]?.category == .generator && blocks[kind]?.outputs.contains(.notes) == true
  }
  package var kinds: [String] { blocks.keys.sorted() }
  package init() {
    generators()
    modulation()
    blocks["Clock"] = Block(.source, [], [.clock]) { f, _ in [.clock: .clock(f.t)] }
    blocks["Harmony"] = Block(.source, [], [.harmony, .chord]) { f, _ in
      let c = f.p.context(f.t)
      return [.harmony: .harmony(c), .chord: .chord(c.chord, remaining: c.remaining)]
    }
    blocks["Transpose"] = Block(
      .processor, [.notes], [.notes], [Parameter("Semitones", 12, -36...36, 1)]
    ) { f, _ in
      guard case .notes(let notes) = f.inputs[.notes] else { return [:] }
      return [
        .notes: .notes(
          notes.map {
            var n = $0
            n.pitch += f.int("Semitones")
            return n
          })
      ]
    }
    blocks["MIDI Output"] = Block(
      .output, [.notes], [.midi],
      [
        Parameter("Channel", 1, 1...16, 1), Parameter("Transpose", 0, -36...36, 1),
        Parameter("Velocity Scale", 1, 0...2),
        Parameter("Program", -1, -1...127, 1),
      ]
    ) { f, s in
      let c = f.int("Channel") - 1
      guard f.p.audible(c) else { return [:] }
      var messages = [Message]()
      let program = f.int("Program")
      if program >= 0 && s.last != program {
        messages.append(Message(f.device, f.n.id, [192 + c, program]))
      }
      s.last = program
      if case .notes(let notes) = f.inputs[.notes] {
        for note in notes {
          let pitch = note.pitch + f.int("Transpose")
          let velocity = Int(
            Double(note.velocity) * f["Velocity Scale"] * f.p.mix[c].volume
              * (0.6 + 0.8 * f.p.global["Energy"]!))
          guard (0...127).contains(pitch), velocity > 0 else { continue }
          let delay = Conductor.delay(note, frame: f)
          // Swing shifts the attack, but the chord still ends on the grid.
          var duration = max(1, note.duration)
          if let remaining = note.chordRemaining, !f.p.fixed, f.p.progression.count > 1 {
            guard delay < remaining else { continue }
            duration = min(duration, remaining - delay)
          }
          messages.append(
            Message(f.device, f.n.id, [144 + c, pitch, min(127, velocity)], duration, delay))
        }
      }
      return messages.isEmpty ? [:] : [.midi: .midi(messages)]
    }
  }
}
