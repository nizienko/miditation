import Foundation

// Compile audible note routes only when the graph, mixer or effective power changes.
// A voice belongs to the generator, even if it feeds several devices via Transpose.
struct Conductor {
  let ensemble: Ensemble
  private var rankByOutput = [Int: Int]()
  private var alternate = Set<Int>()
  private var arpCount = 0
  private var voiceCount = 0

  init(_ order: [RenderNode], inputs: [Int: [Edge]], disabled: Set<Int>, project: Project) {
    var upstream = [Int: Int]()
    var routes = [Int: Int]()
    var arps = Set<Int>()
    var melodies = Set<Int>()
    for item in order where !disabled.contains(item.node.id) {
      let node = item.node
      let edges = inputs[node.id] ?? []
      switch node.kind {
      case "Drum", "Bass", "Pad", "Arpeggiator", "Melody":
        let required = item.block.inputs.filter { $0 == .clock || $0 == .harmony || $0 == .chord }
        guard required.allSatisfy({ port in
          edges.contains { $0.port == port && !disabled.contains($0.from) }
        }) else { continue }
        if node.kind == "Arpeggiator" {
          guard item.values["Probability"] != 0 || item.target?.name == "Probability" else {
            continue
          }
          arps.insert(node.id)
        } else if node.kind == "Melody" {
          melodies.insert(node.id)
        }
        upstream[node.id] = node.id
      case "Transpose", "MIDI Output":
        guard let edge = edges.first(where: { $0.port == .notes }),
          let source = upstream[edge.from]
        else { continue }
        if node.kind == "Transpose" {
          upstream[node.id] = source
        } else {
          let channel = Int((item.values["Channel"] ?? 1).rounded()) - 1
          guard project.audible(channel), project.mix[channel].volume > 0,
            item.values["Velocity Scale"] != 0 || item.target?.name == "Velocity Scale"
          else { continue }
          routes[node.id] = source
        }
      default: break
      }
    }
    ensemble = Ensemble(routes: routes, project: project)
    let audible = Set(routes.values)
    var voices = audible.intersection(arps).sorted()
    arpCount = voices.count
    for (index, id) in voices.enumerated() where index % 2 == 1 { alternate.insert(id) }
    // With only one arp, let Melody take the call during Interlude.
    if arpCount == 1, let melody = audible.intersection(melodies).min() { voices.append(melody) }
    voiceCount = voices.count
    let ranks = Dictionary(uniqueKeysWithValues: voices.enumerated().map { ($1, $0) })
    rankByOutput = routes.compactMapValues { ranks[$0] }
  }

  func isAlternate(_ id: Int) -> Bool { alternate.contains(id) }

  // One decision for this tick, after gates and transposition, before MIDI budgeting.
  // Empty slots fall through to the next actual attack. Controls never compete.
  func arrange(
    _ events: inout [Message], at tick: Int, project p: Project, section: LiveSection,
    next: LiveMode?
  ) {
    guard voiceCount > 1, events.count > 1, p.cohesion > 0 else { return }
    let phase = tick % p.bar
    let preferred: Int
    var accent = false
    switch section.mode {
    case .interlude:
      let group = phase < p.bar / 2 ? 1 : 0
      let pairs = (voiceCount + 1 - group) / 2
      preferred = group + 2 * (((tick - section.start) / p.bar) % pairs)
    case .breakdown where arpCount > 1:
      preferred = (phase / ppq) % voiceCount
    case .build where arpCount > 1:
      preferred = (phase / section.buildRate(at: tick)) % voiceCount
      let finalBar = tick >= section.start + section.duration - p.bar
      let quietExit = finalBar && (next == .breakdown || next == .cut)
      accent = phase == 0 && !quietExit
    default: return
    }

    var winner: Int?
    var bestDistance = voiceCount
    var competing = false
    for event in events where event.duration > 0 {
      guard let rank = rankByOutput[event.source] else { continue }
      if let winner, rank != winner { competing = true }
      let distance = (rank + voiceCount - preferred) % voiceCount
      if distance < bestDistance {
        bestDistance = distance
        winner = rank
      }
    }
    guard competing, let winner else { return }
    // Stable thresholds make a gradual sweep reproducible without consuming any
    // generator's random stream. Every output of a voice gets the same threshold.
    var accents = Set<Int>()
    if accent {
      // Compare whole pitch sets after transposition. A split route is indivisible.
      var voicings = [Int: Set<UInt8>]()
      for event in events where event.duration > 0 {
        if let rank = rankByOutput[event.source] {
          voicings[rank, default: []].insert(event.bytes[1])
        }
      }
      var used = Set<UInt8>()
      for rank in voicings.keys.sorted() {
        let pitches = voicings[rank]!
        if used.isDisjoint(with: pitches) {
          accents.insert(rank)
          used.formUnion(pitches)
        }
      }
    }
    events.removeAll { event in
      guard event.duration > 0, let rank = rankByOutput[event.source], rank != winner else {
        return false
      }
      if accents.contains(rank) { return false }
      return counterRandom(seed: p.seed, node: rank, index: tick, stream: 43) < p.cohesion
    }
  }

  static func delay(_ note: Note, frame f: Frame) -> Int {
    let peak = Int(f.p.swing * 12)
    guard f.section != nil, f.p.cohesion > 0 else {
      return note.delay + (f.step % 2 == 1 ? peak : 0)
    }
    // Triangle interpolation keeps adjacent 32nds apart even at maximum swing.
    let phase = f.barTick % 48
    return f.barTick == 0 ? 0 : note.delay + peak * min(phase, 48 - phase) / 24
  }
}
