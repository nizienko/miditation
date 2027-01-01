import XCTest

@testable import MusicEngine

final class ConductorTests: XCTestCase {
  private func arps(_ count: Int = 2) -> Project {
    var p = Project()
    p.cohesion = 1
    for i in 0..<count {
      let id = i + 2
      p.nodes += [
        Node("Arpeggiator", id, 0, 0, ["Variation": 0]),
        Node("MIDI Output", id + 10, 0, 0, ["Channel": Double(i + 1)]),
      ]
      p.edges += [Edge(0, .clock, id), Edge(1, .chord, id), Edge(id, .notes, id + 10)]
    }
    return p
  }

  private func attacks(_ e: Engine, until end: Int) -> [Int: [Int]] {
    var result = [Int: [Int]]()
    while e.tick < end {
      let tick = e.tick
      for m in e.next() where m.bytes[0] >> 4 == 9 { result[tick, default: []].append(m.channel) }
    }
    return result
  }

  func testCohesionPersistenceAndLegacyBypass() throws {
    var p = Project.demo(0)
    XCTAssertEqual(p.cohesion, 0.5)
    p.cohesion = 0.73
    XCTAssertEqual(try Project.open(p.json()).cohesion, 0.73)
    p.global["Cohesion"] = nil
    XCTAssertEqual(try Project.open(p.json()).cohesion, 0)
    p.cohesion = 1.01
    XCTAssertThrowsError(try p.json())
  }

  func testContinuousSweepPreservesPulseAndIsReproducible() throws {
    var p = arps()
    func run(_ amount: Double) throws -> [Int: [Int]] {
      p.cohesion = amount
      let e = try Engine(p)
      e.trigger(.build, bars: 4)
      return attacks(e, until: 4 * p.bar)
    }
    let dry = try run(0)
    let half = try run(0.5)
    let full = try run(1)
    XCTAssertEqual(half, try run(0.5))
    XCTAssertEqual(Set(full.keys), Set(dry.keys))
    XCTAssertEqual(Set(half.keys), Set(dry.keys))
    XCTAssertEqual(full.count, 60)
    XCTAssertTrue(dry.values.allSatisfy { $0.count == 2 })
    XCTAssertTrue(full.values.allSatisfy { $0.count == 1 })
    let shared = half.values.filter { $0.count == 2 }.count
    XCTAssertTrue(shared > 0 && shared < full.count)
  }

  func testLiveEditDoesNotRewindQueueOrReleaseHeldNotes() throws {
    let p = arps()
    let e = try Engine(p)
    e.trigger(.breakdown, bars: 2)
    e.trigger(.drop, bars: 1)
    let queued = e.performance.queue.last
    XCTAssertEqual(attacks(e, until: 1)[0], [0])
    e.setCohesion(0)
    XCTAssertEqual(e.tick, 1)
    XCTAssertEqual(e.scheduler.active.count, 1)
    XCTAssertEqual(attacks(e, until: 97)[96], [0, 1])
    e.setCohesion(1)
    XCTAssertEqual(attacks(e, until: 193)[192], [0])
    XCTAssertEqual(e.performance.active?.start, 0)
    XCTAssertEqual(e.performance.queue.first, queued)
    _ = attacks(e, until: 2 * p.bar + 1)
    XCTAssertEqual(e.performance.active?.mode, .drop)
  }

  func testTransposeFanOutAndProgramMessages() throws {
    var p = arps()
    p.nodes += [Node("Transpose", 24), Node("MIDI Output", 25, 0, 0, ["Channel": 3])]
    p.edges += [Edge(2, .notes, 24), Edge(24, .notes, 25)]
    p.nodes[p.nodes.firstIndex { $0.id == 13 }!].values["Program"] = 17
    let e = try Engine(p)
    e.trigger(.breakdown, bars: 2)
    let first = e.next()
    XCTAssertTrue(first.contains { $0.bytes == [193, 17] })
    let pitches = first.filter { $0.bytes[0] >> 4 == 9 }.map { Int($0.bytes[1]) }
    XCTAssertEqual(pitches.count, 2)
    XCTAssertEqual(abs(pitches[0] - pitches[1]), 12)
    XCTAssertEqual(attacks(e, until: 97)[96], [1])
    p.mix[1].mute = true
    _ = try e.update(p)
    let solo = attacks(e, until: 385)
    XCTAssertEqual(solo[288], [0, 2])
    p.mix[1].mute = false
    p.nodes[p.nodes.firstIndex { $0.id == 24 }!].enabled = false
    _ = try e.update(p)
    let changed = attacks(e, until: 769)
    XCTAssertEqual(changed[576], [0, 2])
    XCTAssertEqual(changed[768], [0, 1])
  }

  func testThreeArpsRotateAndFallBackOnRests() throws {
    var p = arps(3)
    let e = try Engine(p)
    e.trigger(.breakdown, bars: 2)
    let first = attacks(e, until: p.bar)
    XCTAssertEqual(first[0], [0])
    XCTAssertEqual(first[96], [1])
    XCTAssertEqual(first[192], [2])
    p.nodes[p.nodes.firstIndex { $0.id == 3 }!].values["Probability"] = 0
    p.mix[0].volume = 0
    _ = try e.update(p)
    let single = attacks(e, until: 2 * p.bar)
    XCTAssertEqual(single.count, 4)
    XCTAssertTrue(single.values.allSatisfy { $0 == [2] })
  }

  func testBuildAccentUsesActualPitchesAndNextCue() throws {
    var p = arps(3)
    for i in p.nodes.indices where [13, 14].contains(p.nodes[i].id) {
      p.nodes[i].values["Transpose"] = 12
    }
    for next in [LiveMode.drop, .breakdown] {
      let e = try Engine(p)
      e.trigger(.build, bars: 1)
      e.trigger(next)
      XCTAssertEqual(attacks(e, until: 1)[0], next == .drop ? [0, 1] : [0])
    }
  }

  func testSingleArpTradesWithMelodyInInterludeOnly() throws {
    var p = Project.demo(0)
    p.cohesion = 1
    p.nodes[p.nodes.firstIndex { $0.kind == "Melody" }!].values["Density"] = 1
    let e = try Engine(p)
    e.trigger(.interlude, bars: 1)
    let notes = attacks(e, until: p.bar)
    XCTAssertTrue(notes[0]!.contains(6))
    XCTAssertFalse(notes[0]!.contains(4))
    XCTAssertTrue(notes[p.bar / 2]!.contains(4))
    XCTAssertTrue(notes.values.allSatisfy { !$0.contains(4) || !$0.contains(6) })
    let file = try p.midi(bars: 2)
    p.cohesion = 0
    XCTAssertEqual(file, try p.midi(bars: 2))
  }
}
