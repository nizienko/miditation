import XCTest

@testable import MusicEngine

final class HarmonyTests: XCTestCase {
  func testAutomaticSeventhsAndExplicitChords() throws {
    var p = Project()
    p.key = 0
    p.mode = 0
    p.progression = (0..<7).map { Segment($0, 1, quality: .seventh) }
    XCTAssertEqual(
      (0..<7).map { p.context($0 * p.beat).name },
      ["Cmaj7", "Dm7", "Em7", "Fmaj7", "G7", "Am7", "Bm7♭5"])
    p.progression = [Segment(0, quality: .minorAdd9)]
    let copy = try Project.open(p.json())
    XCTAssertEqual(copy.context(0).chord, [48, 51, 55, 62])
    p.key = 2
    XCTAssertEqual(p.context(0).name, "Dm(add9)")
    XCTAssertEqual(p.context(0).chord, [50, 53, 57, 64])
  }

  func testAppendFourAndLegacyProgression() throws {
    let old = try JSONDecoder().decode(Segment.self, from: Data(#"{"beats":5,"degree":3}"#.utf8))
    var p = Project()
    XCTAssertEqual(p.progression.count, 8)
    p.progression = [old]
    p.beats = 3
    p.appendFourChords()
    XCTAssertEqual(p.progression.map(\.beats), [5, 3, 3, 3, 3])
    XCTAssertEqual(p.context(0).name, "Dm")
    p.progression = Array(repeating: old, count: 253)
    p.appendFourChords()
    XCTAssertEqual(p.progression.count, 253)
  }

  func testPadArpAndMelodyFollowAllChordChoices() throws {
    var p = Project.demo(0)
    p.progression = ChordQuality.allCases.map { Segment(0, 2, quality: $0) }
    let arp = try XCTUnwrap(p.nodes.firstIndex { $0.kind == "Arpeggiator" })
    p.nodes[arp].values = ["Variation": 0, "Octaves": 2]
    let engine = try Engine(p)
    for step in p.progression.indices {
      let chord = p.context(step * 2 * p.beat).chord
      var pad = Set<Int>()
      var notes = [Int]()
      for _ in 0..<(2 * p.beat) {
        for m in engine.next() where m.bytes[0] >> 4 == 9 {
          let pitch = Int(m.bytes[1])
          if m.channel == 4 { notes.append(pitch) }
          if m.channel == 5 { pad.insert(pitch % 12) }
          if m.channel == 6 { XCTAssertTrue(chord.contains { $0 % 12 == pitch % 12 }) }
        }
      }
      XCTAssertEqual(pad, Set(chord.map { $0 % 12 }))
      if chord.count == 4 { XCTAssertEqual(notes, (chord + chord.map { $0 + 12 }).sorted()) }
    }
  }

  func testDemoMelodiesUseChordTonesByDefault() throws {
    for style in Project.styles.indices {
      let p = Project.demo(style)
      let engine = try Engine(p)
      for tick in 0..<(8 * p.bar) {
        for m in engine.next() where m.bytes[0] == 150 {
          let chord = p.context(tick).chord.map { $0 % 12 }
          XCTAssertTrue(chord.contains(Int(m.bytes[1]) % 12), "\(p.name) at \(tick)")
        }
      }
    }
  }

  func testNarrowRangeKeepsChordTones() throws {
    var p = Project()
    p.global["Tension"] = 0
    p.progression = (0..<7).map { Segment($0, 1) }
    p.nodes += [
      Node("Melody", 2, 0, 0, ["Range": 7, "Density": 1]), Node("MIDI Output", 3),
    ]
    p.edges = [Edge(0, .clock, 2), Edge(1, .harmony, 2), Edge(2, .notes, 3)]
    let engine = try Engine(p)
    var attacks = 0
    for tick in 0..<(28 * p.beat) {
      for m in engine.next() where m.bytes[0] == 144 {
        let pitch = Int(m.bytes[1])
        XCTAssertTrue((60...67).contains(pitch))
        XCTAssertTrue(p.context(tick).chord.contains { $0 % 12 == pitch % 12 }, "Tick \(tick)")
        attacks += 1
      }
    }
    XCTAssertEqual(attacks, 56)
  }

  func testShortChordsReleaseEvenWithSwing() throws {
    var p = Project()
    p.unit = 16
    p.swing = 1
    p.progression = [Segment(0, 1), Segment(1, 1)]
    p.nodes += [
      Node("Bass", 2, 0, 0, ["Gate": 1, "Syncopation": 1]),
      Node("Arpeggiator", 3, 0, 0, ["Gate": 1, "Rate": 0]),
      Node("Pad", 4), Node("Melody", 5, 0, 0, ["Density": 1]),
    ]
    for id in 2...5 {
      p.nodes.append(Node("MIDI Output", id + 4, 0, 0, ["Channel": Double(id)]))
      p.edges += [
        Edge(0, .clock, id), Edge(1, id == 3 ? .chord : .harmony, id), Edge(id, .notes, id + 4),
      ]
    }
    let engine = try Engine(p)
    var heard = Set<Int>()
    for tick in 0..<p.bar {
      let chord = p.context(tick).chord.map { $0 % 12 }
      _ = engine.next()
      for voice in engine.scheduler.active {
        let m = voice.message
        heard.insert(m.channel)
        XCTAssertTrue(chord.contains(Int(m.bytes[1]) % 12), "Channel \(m.channel + 1) at \(tick)")
      }
    }
    XCTAssertEqual(heard, Set(1...4))
  }

  func testSwingDoesNotStartOldArpeggioOnNewChord() throws {
    var p = Project()
    p.swing = 1
    p.unit = 8
    p.beats = 1
    p.progression = [Segment(0, 1), Segment(1, 1)]
    p.nodes += [Node("Arpeggiator", 2, 0, 0, ["Rate": 3]), Node("MIDI Output", 3)]
    p.edges = [Edge(0, .clock, 2), Edge(1, .chord, 2), Edge(2, .notes, 3)]
    for fixed in [false, true] {
      p.fixed = fixed
      let engine = try Engine(p)
      for _ in 0..<p.beat { _ = engine.next() }
      let attacks = engine.next().filter { $0.bytes[0] == 144 }
      XCTAssertEqual(attacks.count, fixed ? 2 : 1)
    }
  }
}
