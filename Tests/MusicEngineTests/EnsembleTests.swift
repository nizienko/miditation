import XCTest

@testable import MusicEngine

final class EnsembleTests: XCTestCase {
  private func demo(_ cohesion: Double = 1) -> Project {
    var p = Project.demo(Project.ensembleStyle)
    p.cohesion = cohesion
    return p
  }

  private func attacks(_ engine: Engine, until end: Int) -> [Int: [Int]] {
    var result = [Int: [Int]]()
    while engine.tick < end {
      let tick = engine.tick
      for m in engine.next() where m.duration > 0 {
        result[m.channel + 1, default: []].append(tick)
      }
    }
    return result
  }

  func testDemoSweepAndExport() throws {
    let dry = demo(0)
    let half = demo(0.5)
    let wet = demo()
    var independent = wet
    for i in independent.nodes.indices { independent.nodes[i].interaction = nil }
    XCTAssertEqual(try dry.midi(bars: 4), try independent.midi(bars: 4))
    XCTAssertNotEqual(try wet.midi(bars: 4), try dry.midi(bars: 4))
    let runs = try [dry, half, wet].map { try attacks(Engine($0), until: 8 * dry.bar) }
    for channel in [1, 2, 3, 6, 7] {
      XCTAssertEqual(runs[0][channel], runs[1][channel])
      XCTAssertEqual(runs[0][channel], runs[2][channel])
    }
    for channel in [4, 5] {
      let hits = runs.map { Set($0[channel] ?? []) }
      XCTAssertTrue(hits[2].isStrictSubset(of: hits[1]))
      XCTAssertTrue(hits[1].isStrictSubset(of: hits[0]))
      XCTAssertFalse(hits[2].isEmpty)
    }
    XCTAssertEqual(runs[2][4], Array(stride(from: 48, to: 8 * dry.bar, by: 96)))
    let lead = try XCTUnwrap(runs[2][7])
    let expected = runs[0][5]?.filter { t in !lead.contains { $0 <= t && t - $0 < 48 } }
    XCTAssertEqual(runs[2][5], expected)
    XCTAssertEqual(runs[1], try attacks(Engine(half), until: 8 * dry.bar))
  }

  func testLiveSweepAndMemory() throws {
    var p = demo(0)
    let e = try Engine(p)
    XCTAssertEqual(attacks(e, until: 1)[4], [0])
    e.setCohesion(1)
    XCTAssertEqual(attacks(e, until: 97)[4], [48])
    e.setCohesion(0)
    XCTAssertEqual(attacks(e, until: 193)[4], [144, 192])
    _ = e.stop()
    p.nodes[p.nodes.firstIndex { $0.id == 8 }!].values["Density"] = 1
    _ = try e.update(p)
    _ = e.next()
    e.setCohesion(1)
    XCTAssertNil(attacks(e, until: 25)[5])  // Remember a lead played during bypass.
    p.cohesion = 1
    p.mix[6].mute = true
    _ = try e.update(p)
    XCTAssertEqual(attacks(e, until: 73)[5], [48, 72])
  }

  func testFanOutAndSourceMute() throws {
    var p = demo()
    p.nodes += [Node("Transpose", 30), Node("MIDI Output", 31, 0, 0, ["Channel": 9])]
    p.edges += [Edge(5, .notes, 30), Edge(30, .notes, 31)]
    let engine = try Engine(p)
    let wet = attacks(engine, until: p.bar)
    XCTAssertEqual(wet[4], wet[9])
    p.mix[0].mute = true
    _ = try engine.update(p)
    let muted = attacks(engine, until: 2 * p.bar)
    XCTAssertEqual(muted[4]?.count, 8)
    XCTAssertEqual(muted[4], muted[9])
  }

  func testComplementAccentsAndStop() throws {
    var p = demo()
    let lead = p.nodes.firstIndex { $0.id == 8 }!
    p.nodes[lead].values["Density"] = 1
    p.nodes[lead].values["Rate"] = 0
    let e = try Engine(p)
    _ = e.next()
    p.name = "Live edit"
    _ = try e.update(p)
    XCTAssertNil(attacks(e, until: 48)[5])
    let reply = try XCTUnwrap(e.next().first { $0.source == 14 && $0.duration > 0 })
    XCTAssertEqual(reply.bytes[2], 95)
    _ = e.stop()
    p.nodes[lead].values["Density"] = 0
    _ = try e.update(p)
    let fresh = try XCTUnwrap(e.next().first { $0.source == 14 && $0.duration > 0 })
    XCTAssertEqual(fresh.bytes[2], 76)
  }

  func testAvoidUsesDueTimeAndPreservesControlsAndReleases() throws {
    let p = demo()
    let ensemble = Ensemble(routes: [10: 2, 13: 5], project: p)
    var scheduler = Scheduler()
    func process(_ messages: [Message], _ tick: Int) -> [Message] {
      scheduler.process(messages, at: tick) {
        ensemble.resolve(&$0, at: tick, project: p, memory: EnsembleMemory())
      }
    }
    let kick = Message(0, 10, [144, 60, 110], 16, 5)
    let bass = Message(0, 13, [147, 45, 98], 10)
    let program = Message(0, 13, [195, 4])
    XCTAssertEqual(process([kick, bass], 0), [bass])
    XCTAssertEqual(process([program, bass], 5), [kick, program])
    XCTAssertEqual(process([], 10).map(\.bytes), [[131, 45, 64]])
    XCTAssertEqual(process([], 21).map(\.bytes), [[128, 60, 64]])
  }

  func testReciprocalRulesLeaveOneVoiceAndAmountCanBypass() throws {
    var p = demo()
    let kick = p.nodes.firstIndex { $0.id == 2 }!
    p.nodes[kick].interaction = Interaction(source: 5, mode: .avoid)
    let first = try attacks(Engine(p), until: p.bar)
    XCTAssertEqual((first[1] ?? []).count + (first[4] ?? []).count, 8)
    p.nodes.reverse()
    XCTAssertEqual(first, try attacks(Engine(p), until: p.bar))
    for i in p.nodes.indices { p.nodes[i].interaction?.amount = 0 }
    XCTAssertEqual(try attacks(Engine(p), until: p.bar)[4]?.count, 8)
  }

  func testInvalidInteraction() throws {
    for source in [0, 5, 10, 999] {
      var p = demo()
      let index = p.nodes.firstIndex { $0.id == 5 }!
      p.nodes[index].interaction?.source = source
      XCTAssertThrowsError(try p.json())
    }
    var p = demo()
    p.nodes[p.nodes.firstIndex { $0.id == 5 }!].interaction?.amount = 1.1
    XCTAssertThrowsError(try p.json())
  }
}
