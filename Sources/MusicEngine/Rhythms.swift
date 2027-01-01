import Foundation

// The order is part of the patch format. A step is one sixteenth, including in odd meters.
struct Groove {
  let name: String
  let steps: [Int]

  init(_ name: String, _ steps: [Int]) {
    self.name = name
    self.steps = steps
  }

  func hits(_ step: Int, rotation: Int) -> Bool {
    steps.contains((step + 16 - rotation) % 16)
  }

  static let drums = [
    Groove("Quarter", [0, 4, 8, 12]),
    Groove("Backbeat", [4, 12]),
    Groove("Offbeat", [2, 6, 10, 14]),
    Groove("Eighths", [0, 2, 4, 6, 8, 10, 12, 14]),
    Groove("Broken", [0, 3, 7, 10, 14]),
    Groove("Half time", [8]),
    Groove("Sixteenths", Array(0..<16)),
    Groove("Tresillo", [0, 6, 12]),
    Groove("Son clave 3–2", [0, 3, 6, 10, 12]),
    Groove("Rumba clave 3–2", [0, 3, 7, 10, 12]),
    Groove("Cinquillo", [0, 2, 3, 5, 6, 8, 10, 11, 13, 14]),
    Groove("Two-step kick", [0, 7, 10]),
    Groove("Breakbeat kick", [0, 6, 9, 10, 15]),
    Groove("Garage hats", [2, 5, 6, 10, 13, 14, 15]),
    Groove("Disco hats", [0, 2, 3, 4, 6, 7, 8, 10, 11, 12, 14, 15]),
    Groove("Skipping", [0, 3, 5, 8, 11, 13]),
    Groove("Double backbeat", [4, 5, 11, 12]),
    Groove("Late roll", [2, 6, 10, 12, 13, 14, 15]),
    Groove("3 + 3 + 3 + 3 + 4", [0, 3, 6, 9, 12]),
  ]

  static let bass = [
    Groove("Offbeat", [2, 6, 10, 14]),
    Groove("Rolling", [1, 2, 3, 5, 6, 7, 9, 10, 11, 13, 14, 15]),
    Groove("Pulse", [0, 4, 8, 12]),
    Groove("Broken", [1, 3, 6, 7, 9, 11, 14, 15]),
    Groove("Tresillo", [0, 6, 12]),
    Groove("Gallop", [0, 2, 3, 4, 6, 7, 8, 10, 11, 12, 14, 15]),
    Groove("Dub", [0, 3, 6, 11]),
    Groove("Funk", [0, 3, 5, 7, 10, 14, 15]),
    Groove("Push", [0, 3, 7, 11, 15]),
    Groove("Bounce", [0, 2, 6, 8, 10, 14]),
    Groove("Two-step", [0, 5, 7, 10, 13]),
    Groove("Eighths", [0, 2, 4, 6, 8, 10, 12, 14]),
  ]
}

// One ordering per cycle. Raising Hits adds pulses without moving existing ones
// in the ranked modes. Reconstruct only the requested step on the clock queue.
struct PulseGrid {
  static let algorithms = ["Euclidean", "Burst", "Twin bursts", "Scatter", "Metric"]
  static let periods = [0, 1, 2, 4, 8]
  let count, hits, rotation, algorithm, seed, node, cycle: Int

  init(_ f: Frame) {
    count = f.int("Steps")
    hits = min(count, f.int("Hits"))
    rotation = f.int("Rotation") % count
    algorithm = f.int("Algorithm")
    seed = f.p.seed &+ f.int("Seed")
    node = f.n.id
    let period = Self.periods[f.int("Refresh")]
    cycle = period == 0 ? 0 : f.step / count / period
  }

  func hit(_ step: Int) -> Bool {
    let i = (step + count - rotation) % count
    switch algorithm {
    case 0: return euclidean(i, count, hits, 0)
    case 1: return i < hits
    case 2:
      let split = (count + 1) / 2
      return i < (hits + 1) / 2 || (i >= split && i - split < hits / 2)
    default:
      // In Metric, prioritize downbeats, then eighths, then the remaining steps.
      func score(_ position: Int) -> Double {
        let priority = algorithm == 4 ? min(2, position.trailingZeroBitCount) : 0
        return Double(priority)
          + counterRandom(
            seed: seed, node: node, index: cycle * 64 + position, stream: 17)
      }
      let value = score(i)
      var rank = 0
      for j in 0..<count {
        let other = score(j)
        if other > value || (other == value && j < i) { rank += 1 }
      }
      return rank < hits
    }
  }
}

extension Frame {
  var grooveHit: Bool {
    let pattern =
      n.kind == "Drum"
      ? Groove.drums[int("Rhythm Pattern")] : Groove.bass[int("Rhythm")]
    return pattern.hits(step, rotation: int("Rotation"))
  }
}

extension Registry {
  // Preview the base pattern before probability, live overrides and fills.
  package func rhythmPreview(
    _ n: Node, project: Project, step: Int, modulation: Double? = nil
  ) -> [Bool] {
    let item = RenderNode(n, project, self)
    var values = item.values
    if let target = item.target, let modulation {
      values[target.name] = target.scaled(modulation)
    }
    func frame(_ i: Int) -> Frame {
      Frame(
        p: project, n: n, t: i * 24, seconds: 0, inputs: [:], values: values,
        section: nil, alternateArp: false)
    }
    if n.kind == "Euclidean Rhythm" {
      let grid = PulseGrid(frame(step))
      return (0..<grid.count).map(grid.hit)
    }
    return (0..<16).map { frame($0).grooveHit }
  }
}
