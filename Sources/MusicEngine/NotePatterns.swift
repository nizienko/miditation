import Foundation

struct Subdivision {
  let label: String
  let ticks: Int

  init(_ label: String, _ ticks: Int) {
    self.label = label
    self.ticks = ticks
  }

  static let rates = [
    Subdivision("1/4", 96), Subdivision("1/8", 48), Subdivision("1/16", 24),
    Subdivision("1/32", 12), Subdivision("1/4 triplet", 64), Subdivision("1/8 triplet", 32),
    Subdivision("1/16 triplet", 16), Subdivision("Dotted 1/8", 72), Subdivision("Dotted 1/16", 36),
  ]
}

extension Frame {
  static let bassLines = ["Root", "Root / fifth", "Octave bounce", "Chord walk", "Approach"]
  static let directions = [
    "Up", "Down", "Up/Down", "Random", "Outside in", "Inside out",
    "Low pedal", "High pedal", "Shuffle",
  ]

  func bassPitch(_ c: Context, attack: Int) -> Int {
    let root = octaveBase + c.root % 12
    switch int("Line") {
    case 1: return root + (attack.isMultiple(of: 2) ? 0 : c.chord[2] - c.root)
    case 2: return root + (attack.isMultiple(of: 2) ? 0 : 12)
    case 3:
      let last = c.chord.count - 1
      let index = last - abs(attack % (2 * last) - last)
      return root + c.chord[index] - c.root
    case 4 where attack > 0 && c.remaining <= p.beat:
      // Lead to the next root using the nearest *current* chord tone.
      let next = p.context(t + c.remaining).root % 12
      let target = octaveBase + next
      let choices = c.chord.flatMap { tone in
        let pitch = octaveBase + tone % 12
        return [pitch, pitch - 12, pitch + 12]
      }
      return choices.filter { $0 != target }.min { abs($0 - target) < abs($1 - target) } ?? root
    default: return root
    }
  }

  func arpIndex(_ j: Int, count: Int) -> Int {
    let i = j % count
    let last = count - 1
    func outsideIn(_ k: Int) -> Int { k % 2 == 0 ? k / 2 : last - k / 2 }
    switch int("Direction") {
    case 0: return i
    case 1: return last - i
    case 2: return last - abs(j % (2 * last) - last)
    case 3: return Int(random(1) * Double(count))
    case 4: return outsideIn(i)
    case 5: return outsideIn(last - i)
    case 6: return j % 2 == 0 ? 0 : 1 + (j / 2) % last
    case 7: return j % 2 == 0 ? last : last - 1 - (j / 2) % last
    default:
      // Fisher-Yates with a stable draw per swap. Rests don't shift later steps.
      var order = Array(0..<count)
      for k in stride(from: last, through: 1, by: -1) {
        let pick = Int(random(20 + k, at: j / count) * Double(k + 1))
        order.swapAt(k, pick)
      }
      return order[i]
    }
  }

  static let melodies = ["Scale walk", "Arch", "Call & response", "Pendulum", "Markov"]

  // Map a contour into the ordered pitches of the register, so ascending
  // phrases can cross octaves without wrapping at the end of a triad.
  func contourPitch(
    _ c: Context, position i: Int, length: Int, generation: Int, useChord: Bool
  ) -> Int? {
    let tones = useChord ? c.chord : c.scale
    let width = int("Range")
    let available = (0...width).filter { offset in tones.contains { $0 % 12 == offset % 12 } }
    let complexity = self["Complexity"] * macro("Complexity")
    let span = 0.45 + 0.55 * complexity
    let phase = Double(i) / Double(length - 1)
    let shape: Double
    switch int("Algorithm") {
    case 1:
      shape = 1 - abs(2 * phase - 1)
    case 2:
      let answer = i >= (length + 1) / 2
      let j = answer ? length - 1 - i : i
      let call = random(9, at: generation * 32 + j)
      shape = answer ? 1 - call : call
    case 3:
      shape = 0.5 + (i.isMultiple(of: 2) ? -0.5 : 0.5) * (1 - phase)
    default:
      // Three states (rising, holding, falling). A leap biases the next
      // transition towards a change of direction. Replay only this motif.
      var position = 0.5
      var direction = 0
      for j in 1..<(i + 1) {
        let index = generation * 32 + j
        let draw = random(9, at: index)
        if draw < 0.15 {
          direction = 0
        } else if direction == 0 {
          direction = draw < 0.575 ? -1 : 1
        } else if draw > 0.7 {
          direction = -direction
        }
        let leap = random(10, at: index) < complexity
        position += Double(direction) * (leap ? 0.42 : 0.19)
        if position < 0 || position > 1 {
          position = 1 - abs(1 - abs(position))
          direction = -direction
        } else if leap {
          direction = -direction
        }
      }
      shape = position
    }
    let center = 0.5 + (random(11, at: generation) - 0.5) * (1 - span)
    var target = (center + span * (shape - 0.5)) * Double(width)
    if random(7) < variation { target += random(12) < 0.5 ? -3 : 3 }
    let pitch = available.min { abs(Double($0) - target) < abs(Double($1) - target) }
    return pitch.map { octaveBase + $0 }
  }
}
