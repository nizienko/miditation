import Foundation

// An offline performance, with two bars of reference groove and two bars of recovery.
let arrangement: [(LiveMode, Int)] = [
  (.fill, 1), (.interlude, 2), (.breakdown, 2), (.build, 4), (.drop, 2), (.cut, 1),
]
struct Attack: Equatable {
  let tick, channel, pitch, velocity: Int
  let mode: LiveMode
}
struct Take {
  func export(_ path: URL, project: Project) throws {
    let events = messages.map { t, m in
      ([String(t)] + m.bytes.map { String($0) }).joined(separator: " ")
    }
    let header = "\(project.bpm) \(project.beats) \(project.unit) \(16 * project.bar)"
    try ([header] + events).joined(separator: "\n").write(
      to: path, atomically: true, encoding: .utf8)
  }

  var attacks: [Attack] = []
  var messages: [(Int, Message)] = []
  var clocks = 0
  var checkedPitches = 0
  var invalidPitches = 0
  var wrongStarts = 0
  var silentViolations = 0
  var clockErrors = 0
  var pairErrors = 0
}

func render(_ project: Project, registry: Registry = Registry()) throws -> Take {
  var p = project
  p.sync = true
  let engine = try Engine(p, registry: registry)
  var take = Take()
  var held = Set<[Int]>()
  var expected = [Int: LiveMode]()
  var pos = 2 * p.bar
  for (mode, bars) in arrangement {
    expected[pos] = mode
    pos += mode == .cut ? p.beat : bars * p.bar
  }
  let end = 16 * p.bar
  let sources = Dictionary(uniqueKeysWithValues: p.nodes.map { ($0.id, $0.kind) })
  let from = Dictionary(
    uniqueKeysWithValues: p.edges.filter { $0.port == .notes }.map { ($0.to, $0.from) })
  for tick in 0...end {
    if tick == p.bar + p.beat {
      for (mode, length) in arrangement { engine.trigger(mode, bars: length) }
    }
    let batch = tick == end ? engine.stop() : engine.next()
    let section = engine.performance.active
    let start = section?.start == tick ? section?.mode : nil
    if start != expected[tick] { take.wrongStarts += 1 }
    let mode = section?.mode ?? .groove
    let clocks = batch.filter { $0.bytes == [248] }.count
    take.clocks += clocks
    if clocks != (tick < end && tick % 4 == 0 ? 1 : 0) { take.clockErrors += 1 }
    for m in batch where m.bytes[0] < 240 {
      take.messages.append((tick, m))
      guard [8, 9].contains(m.bytes[0] >> 4) else { continue }
      let pitch = Int(m.bytes[1])
      let key = [Int(m.device), m.channel, pitch]
      if m.bytes[0] >> 4 == 8 {
        if held.remove(key) == nil { take.pairErrors += 1 }
        continue
      }
      if !held.insert(key).inserted { take.pairErrors += 1 }
      let kind = sources[from[m.source] ?? -1]
      if !p.audible(m.channel) || section?.effectiveMode(at: tick) == .cut
        || (mode == .breakdown && (kind == "Drum" || kind == "Bass"))
        || (mode == .build && kind == "Bass")
      {
        take.silentViolations += 1
      }
      // The six reference patches route straight to MIDI with no transposition.
      if kind == "Arpeggiator" || kind == "Pad" || kind == "Bass"
        || (kind == "Melody" && p.global["Tension"] == 0)
      {
        take.checkedPitches += 1
        if !p.context(tick).chord.contains(where: { $0 % 12 == pitch % 12 }) {
          take.invalidPitches += 1
        }
      }
      take.attacks.append(
        Attack(
          tick: tick, channel: m.channel + 1, pitch: pitch,
          velocity: Int(m.bytes[2]), mode: mode))
    }
  }
  take.pairErrors += held.count
  return take
}

func report(_ take: Take, project p: Project) {
  print(
    "Attacks", take.attacks.count, "clock", take.clocks, "chord", take.checkedPitches, "outside",
    take.invalidPitches,
    "pair", take.pairErrors, "starts", take.wrongStarts, "silence", take.silentViolations)
  for mode in [LiveMode.groove, .fill, .interlude, .breakdown, .build, .drop, .cut] {
    let events = take.attacks.filter {
      $0.mode == mode && ($0.mode != .groove || $0.tick < 2 * p.bar)
    }
    let a = events.filter { $0.channel == 3 }
    let b = events.filter { $0.channel == 4 }
    let together = b.filter { x in a.contains { $0.tick == x.tick } }.count
    let unison = b.filter { x in a.contains { $0.tick == x.tick && $0.pitch == x.pitch } }.count
    let byChannel = [1, 3, 4, 9, 10, 13].map { c in events.filter { $0.channel == c }.count }
    print(mode.rawValue, byChannel, "together", together, "unison", unison)
  }
}

func compare(_ p: Project) throws -> (Take, Take) {
  var dry = p, wet = p
  dry.cohesion = 0
  wet.cohesion = 1
  return (try render(dry), try render(wet))
}
var patches = Project.styles.indices.map { Project.demo($0) }
for path in CommandLine.arguments.dropFirst() {
  let p = try Project.open(Data(contentsOf: URL(fileURLWithPath: path)))
  patches.append(p)
  print(path)
  let (a, b) = try compare(p)
  report(a, project: p)
  report(b, project: p)
  try dropAnchors(p)
  if p.nodes.contains(where: { $0.interaction != nil }) {
    // The test1 prototype predates ensemble rules. Check a repeat performance instead.
    let repeatWet = try compare(p).1
    precondition(repeatWet.messages.elementsEqual(b.messages, by: { $0 == $1 }))
    print("100% replays the same Ensemble events and timing")
  } else if p.beats == 4 && p.unit == 4 && p.swing == 0 {
    // Keep the original two-pass experiment as an independent reference for test1.
    var original = p
    original.cohesion = 0
    let prototype = Coordinator(original)
    let registry = prototype.registry()
    _ = try render(original, registry: registry)
    prototype.replay()
    let reference = try render(original, registry: registry)
    precondition(reference.messages.elementsEqual(b.messages, by: { $0 == $1 }))
    print("100% matches prototype MIDI and timing")
    original.cohesion = 0.5
    let half = try render(original)
    print("50% Cohesion")
    report(half, project: p)
    // The local test1 patches route arps to 3 and 4 and use a straight global clock.
    func pulses(_ t: Take) -> Set<Int> {
      Set(t.attacks.filter { [3, 4].contains($0.channel) && $0.mode == .build }.map(\.tick))
    }
    print(
      "Distinct Build pulses", pulses(a).count, pulses(b).count, "same positions",
      pulses(a) == pulses(b))
    precondition(pulses(a) == pulses(b))
    let changed = [LiveMode.interlude, .breakdown, .build]
    func unaffected(_ take: Take) -> [Attack] {
      take.attacks.filter { !changed.contains($0.mode) || ![3, 4].contains($0.channel) }
    }
    precondition(unaffected(a) == unaffected(b))
  }
  let dir = URL(fileURLWithPath: ".build/live-sync")
  let stem = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
  try a.export(dir.appendingPathComponent(stem + " - A.events"), project: p)
  try b.export(dir.appendingPathComponent(stem + " - B.events"), project: p)
}

try probes()
try recovery()
try stress(patches)
