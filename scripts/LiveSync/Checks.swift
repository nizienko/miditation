import Foundation

func stress(_ patches: [Project]) throws {
  var runs = 0
  var variants = [0, 0]
  var checked = [0, 0]
  var clocks = 0
  var notes = 0
  var pitches = 0
  var errors = [Int](repeating: 0, count: 5)
  for original in patches {
    for (beats, unit) in [(4, 4), (3, 8), (7, 8), (7, 16)] {
      for swing in [original.swing, 1] {
        var p = original
        p.beats = beats
        p.unit = unit
        p.swing = swing
        let (a, b) = try compare(p)
        for (i, t) in [a, b].enumerated() {
          variants[i] += t.attacks.count
          checked[i] += t.checkedPitches
          runs += 1
          clocks += t.clocks
          notes += t.attacks.count
          pitches += t.checkedPitches
          let results = [
            t.wrongStarts, t.clockErrors, t.pairErrors, t.invalidPitches, t.silentViolations,
          ]
          for i in results.indices { errors[i] += results[i] }
          if results.contains(where: { $0 > 0 }) {
            print("FAIL", p.name, beats, unit, swing, results)
          }
        }
      }
    }
  }
  print("Attacks A/B", variants, "chord checks A/B", checked)
  print(
    "Runs (A+B)", runs, "clocks", clocks, "attacks", notes, "pitch checks", pitches, "errors",
    errors)
  precondition(errors.allSatisfy { $0 == 0 })
}

func probes() throws {
  var p = Project.demo(0)
  p.swing = 1
  let (a, b) = try compare(p)
  for t in [a, b] {
    let ticks = t.attacks.filter { $0.mode == .build && $0.channel == 5 }.map(\.tick)
    print("Swing 100%: Build arp attacks", ticks.count, "unique ticks", Set(ticks).count)
  }
  func distinct(_ t: Take) -> Int {
    Set(t.attacks.filter { $0.mode == .build && $0.channel == 5 }.map(\.tick)).count
  }
  precondition(distinct(b) == 60)
  p.beats = 7
  p.unit = 16
  let (odd, aligned) = try compare(p)
  for t in [odd, aligned] {
    let first = t.attacks.first { $0.mode == .drop && $0.channel == 1 }!
    print("7/16: first Drop kick offset", first.tick - 11 * p.bar)
  }
  precondition(aligned.attacks.contains { $0.tick == 11 * p.bar && $0.channel == 1 })
  // An inaudible arpeggiator must not swap the phrasing of an audible one.
  var pair = Project.demo(0)
  pair.nodes += [Node("Arpeggiator", 30), Node("MIDI Output", 31, 0, 0, ["Channel": 8])]
  pair.edges += [Edge(0, .clock, 30), Edge(1, .chord, 30), Edge(30, .notes, 31)]
  pair.mix[4].mute = true
  let (muted, revisedMuted) = try compare(pair)
  pair.nodes[pair.nodes.firstIndex { $0.id == 6 }!].enabled = false
  let (disabled, revisedDisabled) = try compare(pair)
  func pattern(_ take: Take) -> [Attack] {
    take.attacks.filter { $0.mode == .interlude && $0.channel == 8 }
  }
  print(
    "Interlude, mute vs power off: attacks equal", pattern(muted) == pattern(disabled),
    "100%", pattern(revisedMuted) == pattern(revisedDisabled))
  precondition(pattern(revisedMuted) == pattern(revisedDisabled))

  let techno = Project.demo(3)
  let (first, second) = try compare(techno)
  let reference = try Engine(techno)
  var hats = [Int]()
  for tick in 0..<(16 * techno.bar) {
    for msg in reference.next() where msg.bytes[0] == 146 { hats.append(tick) }
  }
  let grid = Set(hats)
  for take in [first, second] {
    let hits = take.attacks.filter { $0.channel == 3 }
    let leaked = hits.filter { !grid.contains($0.tick) }.count
    print("External rhythm: hats", hits.count, "outside original grid", leaked)
    precondition(leaked == 0)
  }
}

func recovery() throws {
  for style in Project.styles.indices {
    let p = Project.demo(style)
    let reference = try Engine(p)
    let (a, b) = try compare(p)
    var cc = [Int: [Message]]()
    var pads = [Int: [Int]]()
    for tick in 0..<(16 * p.bar) {
      for m in reference.next() {
        if m.bytes[0] >> 4 == 11 { cc[tick, default: []].append(m) }
        if tick >= 14 * p.bar && m.bytes[0] == 149 {
          pads[tick, default: []].append(Int(m.bytes[1]))
        }
      }
    }
    for (i, take) in [a, b].enumerated() {
      var actual = [Int: [Int]]()
      var controls = [Int: [Message]]()
      for (tick, m) in take.messages {
        if m.bytes[0] >> 4 == 11 { controls[tick, default: []].append(m) }
        if tick >= 14 * p.bar && m.bytes[0] == 149 {
          actual[tick, default: []].append(Int(m.bytes[1]))
        }
      }
      let differences = Set(pads.keys).union(actual.keys).filter { pads[$0] != actual[$0] }
      print(
        p.name, i == 0 ? "A" : "B", "CC matches", controls == cc, "changed Pad onsets",
        differences.count)
      precondition(controls == cc)
      if i == 1 { precondition(differences.isEmpty) }
    }
  }
}

func dropAnchors(_ p: Project) throws {
  let e = try Engine(p)
  for _ in 0..<4 { e.trigger(.drop, bars: 8) }
  var both = 0
  for tick in 0..<(32 * p.bar) {
    let events = e.next()
    if tick % p.bar == 0 && events.contains(where: { $0.bytes[0] == 144 })
      && events.contains(where: { $0.bytes[0] == 152 })
    {
      both += 1
    }
  }
  print("Drop, shared kick & bass downbeats on channels 9 + 1", both, "of 32")
}
