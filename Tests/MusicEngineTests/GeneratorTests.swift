import XCTest

@testable import MusicEngine

final class GeneratorTests: XCTestCase {
  func testStartOctaveShiftsEveryNoteGeneratorAndSurvivesSaving() throws {
    let registry = Registry()
    let defaults = ["Drum": 4.0, "Bass": 2, "Arpeggiator": 3, "Pad": 3, "Melody": 4]
    let kinds = registry.kinds.filter {
      registry.category($0) == .generator && registry.outputs($0).contains(.notes)
    }
    XCTAssertEqual(Set(kinds), Set(defaults.keys))
    var p = Project.demo(0)
    p.global["Tension"] = 1
    let original = try Engine(p)
    for i in p.nodes.indices {
      let kind = p.nodes[i].kind
      guard let base = defaults[kind] else { continue }
      let param = try XCTUnwrap(registry.params(kind).first { $0.name == "Octave" })
      XCTAssertEqual(param.initial, base)
      XCTAssertEqual(param.range, 0...6)
      p.nodes[i].values["Octave"] = base + 1
    }
    let raised = try Engine(Project.open(p.json()))
    var heard = Set<Int>()
    for _ in 0..<(8 * p.bar) {
      let a = original.next()
      let b = raised.next()
      XCTAssertEqual(a.count, b.count)
      for (before, after) in zip(a, b) {
        var expected = before.bytes
        if [8, 9].contains(expected[0] >> 4) {
          heard.insert(before.channel)
          expected[1] += 12
        }
        XCTAssertEqual(expected, after.bytes)
      }
    }
    XCTAssertEqual(heard, Set(0...6))
  }

  func testLivePadOctaveReleasesOnlyItsOwnVoices() throws {
    var p = Project.demo(0)
    let pad = try XCTUnwrap(p.nodes.firstIndex { $0.kind == "Pad" })
    p.nodes[pad].values["Octaves"] = -1
    let engine = try Engine(p)
    let chord = p.context(0).chord
    XCTAssertEqual(
      engine.next().filter { $0.channel == 5 }.map { Int($0.bytes[1]) }, chord.map { $0 - 12 })
    p.nodes[pad].values["Octave"] = 4
    let released = try engine.update(p)
    XCTAssertEqual(released.map { $0.bytes[0] }, [133, 133, 133])
    XCTAssertEqual(engine.next().filter { $0.channel == 5 }.map { Int($0.bytes[1]) }, chord)
  }

  func testOctaveExtremesKeepPadVoicesAndArpeggioPulse() throws {
    for (octave, offset) in [(0.0, -2.0), (6.0, 2.0)] {
      var p = Project()
      p.key = octave == 0 ? 0 : 11
      p.progression = [Segment(octave == 0 ? 0 : 6, quality: .add9)]
      p.nodes += [
        Node("Pad", 2, 0, 0, ["Octave": octave, "Octaves": offset]),
        Node("Arpeggiator", 3, 0, 0, ["Octave": octave, "Octaves": 4]),
        Node("MIDI Output", 4), Node("MIDI Output", 5, 0, 0, ["Channel": 2]),
      ]
      p.edges = [
        Edge(0, .clock, 2), Edge(0, .clock, 3), Edge(1, .harmony, 2), Edge(1, .chord, 3),
        Edge(2, .notes, 4), Edge(3, .notes, 5),
      ]
      let engine = try Engine(p)
      let chord = p.context(0).chord.map { $0 % 12 }
      for tick in 0..<p.bar {
        let messages = engine.next()
        if tick == 0 {
          let pad = messages.filter { $0.bytes[0] == 144 }
          XCTAssertEqual(pad.map { Int($0.bytes[1]) % 12 }, chord)
        }
        let arp = messages.filter { $0.bytes[0] == 145 }
        XCTAssertEqual(arp.count, tick % 24 == 0 ? 1 : 0)
        XCTAssertTrue(arp.allSatisfy { chord.contains(Int($0.bytes[1]) % 12) })
      }
    }
  }

  func testOctaveFollowsLiveMacroAndLFOOverride() throws {
    var p = Project()
    var drum = Node("Drum", 2, 0, 0, ["Rhythm Pattern": 6])
    drum.links["Octave"] = "Variation"
    drum.target = "Octave"
    p.nodes += [drum, Node("MIDI Output", 3), Node("LFO", 4, 0, 0, ["Offset": 1, "Depth": 0])]
    p.edges = [Edge(0, .clock, 2), Edge(2, .notes, 3), Edge(0, .clock, 4)]
    let engine = try Engine(p)
    func stepPitch() -> UInt8? {
      let pitch = engine.next().first { $0.bytes[0] == 144 }?.bytes[1]
      for _ in 1..<24 { _ = engine.next() }
      return pitch
    }
    XCTAssertEqual(stepPitch(), 48)
    p.global["Variation"] = 0
    _ = try engine.update(p)
    XCTAssertEqual(stepPitch(), 12)
    p.edges.append(Edge(4, .modulation, 2))
    _ = try engine.update(p)
    XCTAssertEqual(stepPitch(), 84)
    p.nodes[2].values["Octave"] = 7
    XCTAssertThrowsError(try engine.update(p))
    XCTAssertEqual(stepPitch(), 84)
  }

  func testEuclidean() {
    for n in 1...32 {
      for h in 0...n { XCTAssertEqual((0..<n).filter { euclidean($0, n, h, 3) }.count, h) }
    }
  }
  func testDemo() throws {
    let p = Project.demo(0)
    let a = try Engine(p)
    let b = try Engine(p)
    var channels = Set<Int>()
    var bass = Set<Int>()
    for _ in 0..<p.bar * 4 {
      let batch = a.next()
      XCTAssertEqual(batch, b.next())
      for m in batch where m.bytes[0] >> 4 == 9 {
        channels.insert(m.channel)
        if m.channel == 3 { bass.insert(Int(m.bytes[1]) % 12) }
      }
    }
    XCTAssertEqual(channels, Set(0...6))
    XCTAssertEqual(bass, Set([9, 5, 0, 7]))
  }
}
