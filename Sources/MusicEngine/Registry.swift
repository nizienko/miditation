import Foundation

struct Note {
  var pitch, velocity, duration: Int
  var delay = 0
}
enum Signal {
  case clock(Int)
  case harmony(Context)
  case chord([Int])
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
  package var kinds: [String] { blocks.keys.sorted() }
  package init() {
    generators()
    modulation()
    blocks["Clock"] = Block(.source, [], [.clock]) { f, _ in [.clock: .clock(f.t)] }
    blocks["Harmony"] = Block(.source, [], [.harmony, .chord]) { f, _ in
      let c = f.p.context(f.t)
      return [.harmony: .harmony(c), .chord: .chord(c.chord)]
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
        Parameter("Velocity Scale", 1, 0...2), Parameter("Enabled", 1, 0...1, 1),
        Parameter("Program", -1, -1...127, 1),
      ]
    ) { f, s in
      let c = f.int("Channel") - 1
      guard f.int("Enabled") == 1, f.p.audible(c) else { return [:] }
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
          let delay = (f.t / 24) % 2 == 1 ? Int(f.p.swing * 12) : 0
          messages.append(
            Message(
              f.device, f.n.id, [144 + c, pitch, min(127, velocity)], max(1, note.duration),
              note.delay + delay))
        }
      }
      return messages.isEmpty ? [:] : [.midi: .midi(messages)]
    }
  }
}
