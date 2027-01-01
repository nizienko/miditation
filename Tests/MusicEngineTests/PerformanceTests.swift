import XCTest

@testable import MusicEngine

final class PerformanceTests: XCTestCase {
  private func render(_ engine: Engine, until end: Int) -> [Message] {
    var events = [Message]()
    while engine.tick < end { events += engine.next() }
    return events
  }

  private func notes(_ events: [Message], _ channel: Int) -> [Message] {
    events.filter { $0.bytes[0] == 144 + channel }
  }

  func testQueueEditsAndReturnInThreeEight() throws {
    var p = Project.demo(0)
    p.beats = 3
    p.unit = 8
    let e = try Engine(p)
    let reference = try Engine(p)
    XCTAssertEqual(e.next(), reference.next())
    e.trigger(.fill)
    e.trigger(.drop)
    e.trigger(.breakdown, bars: 2)
    let ids = e.performance.queue.map(\.id)
    e.editQueue(.remove(ids[0]))
    e.editQueue(.move(ids[2], earlier: true))
    XCTAssertEqual(e.performance.queue.map(\.mode), [.breakdown, .drop])
    XCTAssertEqual(render(e, until: p.bar), render(reference, until: p.bar))
    let start = e.next()
    XCTAssertEqual(e.performance.active?.duration, 2 * p.bar)
    XCTAssertTrue(notes(start, 0).isEmpty)
    XCTAssertTrue(notes(start, 3).isEmpty)
    e.trigger(.groove)
    _ = render(e, until: p.bar + p.beat)
    XCTAssertEqual(e.performance.active?.mode, .breakdown)
    _ = e.next()
    XCTAssertNil(e.performance.active)
    XCTAssertTrue(e.performance.queue.isEmpty)
    XCTAssertEqual(try e.project.json(), try p.json())
  }

  func testPreparedQueueRepeatsAndKeepsEachLength() throws {
    let p = Project.demo(0)
    var prepared = Performance()
    prepared.edit(.append(.interlude, bars: 2))
    prepared.edit(.append(.interlude, bars: 1))
    prepared.edit(.append(.fill, bars: 8))
    XCTAssertEqual(Set(prepared.queue.map(\.id)).count, 3)
    let e = try Engine(p, prepared: prepared)
    _ = e.next()
    XCTAssertEqual(e.performance.active?.duration, 2 * p.bar)
    XCTAssertEqual(e.performance.queue.map(\.bars), [1, 1])
    // A click from the last UI snapshot must not affect the new head.
    e.editQueue(.remove(prepared.queue[0].id))
    e.editQueue(.move(prepared.queue[0].id, earlier: false))
    e.trigger(.drop, bars: 4)
    _ = render(e, until: 2 * p.bar)
    XCTAssertEqual(e.performance.active?.start, 0)
    _ = e.next()
    XCTAssertEqual(e.performance.active?.start, 2 * p.bar)
    XCTAssertEqual(e.performance.active?.mode, .interlude)
    _ = render(e, until: 3 * p.bar + 1)
    XCTAssertEqual(e.performance.active?.mode, .fill)
    _ = render(e, until: 4 * p.bar + 1)
    XCTAssertEqual(e.performance.active?.mode, .drop)
    XCTAssertEqual(e.performance.active?.duration, 4 * p.bar)
    _ = render(e, until: 8 * p.bar + 1)
    XCTAssertNil(e.performance.active)
    XCTAssertTrue(e.performance.queue.isEmpty)
  }

  func testBuildUsesExplicitSuccessorAndClearKeepsActiveSection() throws {
    let p = Project.demo(0)
    let e = try Engine(p)
    e.trigger(.build, bars: 1)
    e.trigger(.drop, bars: 4)
    e.trigger(.breakdown, bars: 1)
    e.editQueue(.move(e.performance.queue[1].id, earlier: false))
    _ = render(e, until: p.bar + 1)
    XCTAssertEqual(e.performance.active?.mode, .breakdown)
    XCTAssertEqual(e.performance.queue.first?.bars, 4)
    e.editQueue(.clear)
    XCTAssertTrue(e.performance.queue.isEmpty)
    _ = render(e, until: 2 * p.bar)
    XCTAssertEqual(e.performance.active?.mode, .breakdown)
    _ = e.next()
    XCTAssertNil(e.performance.active)
  }

  func testCutThenBarQuantizedCueAndAutoFillPriority() throws {
    var p = Project.demo(0)
    p.beats = 3
    p.unit = 8
    let e = try Engine(p)
    e.setAutoFill(4)
    e.trigger(.breakdown, bars: 2)
    e.trigger(.cut, bars: 8)
    e.trigger(.build, bars: 2)
    e.trigger(.drop, bars: 4)
    _ = render(e, until: 2 * p.bar + 1)
    XCTAssertEqual(e.performance.active?.mode, .cut)
    _ = render(e, until: 2 * p.bar + p.beat + 1)
    XCTAssertNil(e.performance.active)
    XCTAssertEqual(e.performance.queue.first?.mode, .build)
    _ = render(e, until: 3 * p.bar + 1)
    XCTAssertEqual(e.performance.active?.mode, .build)
    _ = render(e, until: 5 * p.bar + 1)
    XCTAssertEqual(e.performance.active?.mode, .drop)
    XCTAssertEqual(e.performance.active?.duration, 4 * p.bar)
  }

  func testFillUsesCurrentDrumsAndReturnsInPhase() throws {
    let p = Project.demo(0)
    let e = try Engine(p)
    let reference = try Engine(p)
    e.trigger(.fill)
    let live = render(e, until: p.bar)
    let normal = render(reference, until: p.bar)
    XCTAssertGreaterThan(notes(live, 1).count, notes(normal, 1).count)
    XCTAssertEqual(live.filter { $0.channel >= 3 }, normal.filter { $0.channel >= 3 })
    XCTAssertEqual(render(e, until: 2 * p.bar), render(reference, until: 2 * p.bar))
    XCTAssertNil(e.performance.active)
  }

  func testInterludeTradesArpeggiatorsAndFollowsCurrentChords() throws {
    var p = Project.demo(0)
    p.cohesion = 0  // Test the independent generator patterns before arbitration.
    p.nodes += [Node("Arpeggiator", 30), Node("MIDI Output", 31, 0, 0, ["Channel": 8])]
    p.edges += [Edge(0, .clock, 30), Edge(1, .chord, 30), Edge(30, .notes, 31)]
    p.progression = [Segment(1, 2, quality: .major7), Segment(3, 2)]
    let e = try Engine(p)
    e.trigger(.interlude, bars: 1)
    let first = render(e, until: p.bar / 2)
    let second = render(e, until: p.bar)
    XCTAssertEqual(notes(first, 4).count, 2)
    XCTAssertEqual(notes(first, 7).count, 8)
    XCTAssertEqual(notes(second, 4).count, 8)
    XCTAssertEqual(notes(second, 7).count, 2)
    XCTAssertGreaterThan(notes(first, 6).count, notes(second, 6).count)
    for (tick, events) in [(0, first), (p.bar / 2, second)] {
      let tones = p.context(tick).chord.map { $0 % 12 }
      for channel in [4, 6, 7] {
        XCTAssertTrue(notes(events, channel).allSatisfy { tones.contains(Int($0.bytes[1]) % 12) })
      }
    }
  }

  func testBuildAcceleratesCutsThenDropsForOneBar() throws {
    let p = Project.demo(0)
    let e = try Engine(p)
    e.trigger(.build, bars: 2)
    let first = render(e, until: p.bar)
    let second = render(e, until: 2 * p.bar - 48)
    XCTAssertTrue(notes(first + second, 3).isEmpty)
    XCTAssertGreaterThan(notes(second, 1).count, notes(first, 1).count)
    let breath = render(e, until: 2 * p.bar)
    XCTAssertFalse(breath.contains { $0.bytes[0] >> 4 == 9 })
    XCTAssertTrue(e.scheduler.active.isEmpty)
    let drop = e.next()
    XCTAssertEqual(e.performance.active?.mode, .drop)
    XCTAssertEqual(notes(drop, 0).first?.bytes[2], 127)
    XCTAssertFalse(notes(drop, 3).isEmpty)
    _ = render(e, until: 3 * p.bar + 1)
    XCTAssertNil(e.performance.active)
  }

  func testCutReleasesPedalSwungNotesAndPadWithoutStoppingClock() throws {
    var p = Project.demo(0)
    p.sync = true
    let cc = try XCTUnwrap(p.nodes.firstIndex { $0.kind == "MIDI CC Output" })
    p.nodes[cc].values = ["Channel": 4, "CC Number": 64, "Minimum": 127, "Maximum": 127]
    let e = try Engine(p)
    _ = e.next()
    e.trigger(.cut)
    _ = render(e, until: p.beat)
    e.scheduler.pending[p.beat] = [Message(0, 10, [144, 60, 100], 8)]
    let pause = render(e, until: 2 * p.beat)
    XCTAssertEqual(pause.filter { $0.bytes == [248] }.count, 24)
    XCTAssertEqual(pause.filter { $0.bytes[0] == 133 }.count, 3)
    XCTAssertEqual(pause.filter { $0.bytes == [179, 64, 0] }.count, 1)
    XCTAssertFalse(pause.contains { $0.bytes[0] >> 4 == 9 })
    let resume = e.next()
    XCTAssertEqual(notes(resume, 5).count, 3)
    XCTAssertTrue(resume.contains { $0.bytes == [179, 64, 127] })
    XCTAssertNil(e.performance.active)
  }

  func testAutoFillYieldsToManualCueAndResetsOnStop() throws {
    let p = Project.demo(0)
    let e = try Engine(p)
    e.setAutoFill(4)
    _ = render(e, until: 3 * p.bar)
    XCTAssertNil(e.performance.active)
    _ = e.next()
    XCTAssertEqual(e.performance.active?.mode, .fill)
    _ = render(e, until: 7 * p.bar)
    e.trigger(.interlude)
    _ = e.next()
    XCTAssertEqual(e.performance.active?.mode, .interlude)
    e.trigger(.cut)
    _ = e.stop(panic: true)
    XCTAssertEqual(e.performance.autoFill, 0)
    XCTAssertTrue(e.performance.queue.isEmpty)
    XCTAssertNil(e.performance.active)
    XCTAssertEqual(e.next(), try Engine(p).next())
  }

  func testGesturesRespectExternalRhythmsPowerAndMixer() throws {
    var p = Project.demo(3)
    let rhythm = try XCTUnwrap(p.nodes.firstIndex { $0.kind == "Euclidean Rhythm" })
    p.nodes[rhythm].enabled = false
    p.mix[0].mute = true
    let e = try Engine(p)
    for mode in LiveMode.allCases {
      e.trigger(mode, bars: 1)
      let events = render(e, until: e.tick + p.bar)
      for channel in [0, 2, 5, 6] { XCTAssertTrue(notes(events, channel).isEmpty) }
    }
  }
}
