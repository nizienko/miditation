import XCTest

@testable import MusicEngine

final class NodePowerTests: XCTestCase {
  private func beat() -> Project {
    var p = Project()
    p.beats = 3
    p.unit = 8
    p.nodes += [
      Node("Drum", 2, 0, 0, ["Rhythm Pattern": 6]), Node("Transpose", 3), Node("MIDI Output", 4),
    ]
    p.edges = [Edge(0, .clock, 2), Edge(2, .notes, 3), Edge(3, .notes, 4)]
    return p
  }

  func testBothDirectionsUseFirstTickOfNextBar() throws {
    for index in [0, 2, 3, 4] {
      var p = beat()
      let e = try Engine(p)
      let reference = try Engine(p)
      XCTAssertEqual(e.next(), reference.next())
      p.nodes[index].enabled = false
      XCTAssertTrue(try e.update(p).isEmpty)
      p.bpm = 90
      XCTAssertTrue(try e.update(p).isEmpty)
      while e.tick < 144 { XCTAssertEqual(e.next(), reference.next()) }
      XCTAssertTrue(e.next().isEmpty)
      XCTAssertEqual(e.disabledNodes, [index])
      p.nodes[index].enabled = true
      XCTAssertTrue(try e.update(p).isEmpty)
      while e.tick < 288 { XCTAssertTrue(e.next().isEmpty) }
      XCTAssertTrue(e.next().contains { $0.bytes == [144, 72, 96] })
    }
  }

  func testOnlyChangedBranchesReleaseAtBoundary() throws {
    var p = Project.demo(2)
    let e = try Engine(p)
    let reference = try Engine(p)
    XCTAssertEqual(e.next(), reference.next())
    let pad = try XCTUnwrap(p.nodes.firstIndex { $0.kind == "Pad" })
    let lfo = try XCTUnwrap(p.nodes.firstIndex { $0.kind == "LFO" })
    p.nodes[pad].enabled = false
    p.nodes[lfo].enabled = false
    XCTAssertTrue(try e.update(p).isEmpty)
    while e.tick < p.bar { XCTAssertEqual(e.next(), reference.next()) }
    let boundary = e.next()
    XCTAssertEqual(boundary.filter { $0.source == 15 && $0.bytes[0] == 133 }.count, 3)
    XCTAssertEqual(e.disabledNodes, [7, 20])
    XCTAssertNil(e.levels[20])
    let unaffected: (Message) -> Bool = { $0.source != 15 && $0.source != 21 }
    XCTAssertEqual(boundary.filter(unaffected), reference.next().filter(unaffected))
    while e.tick < 2 * p.bar { XCTAssertEqual(e.next(), reference.next().filter(unaffected)) }
  }

  func testCancelAndRestart() throws {
    var p = beat()
    let e = try Engine(p)
    _ = e.next()
    p.nodes[2].enabled = false
    _ = try e.update(p)
    p.nodes[2].enabled = true
    _ = try e.update(p)
    while e.tick < p.bar { _ = e.next() }
    XCTAssertTrue(e.next().contains { $0.bytes[0] == 144 })
    p.nodes[2].enabled = false
    _ = try e.update(p)
    _ = e.stop()
    XCTAssertTrue(e.next().isEmpty)
    XCTAssertEqual(e.disabledNodes, [2])
  }

  func testBoundaryClearsPendingNotesAndReleasesPedal() throws {
    var p = beat()
    p.nodes += [
      Node("LFO", 5),
      Node("MIDI CC Output", 6, 0, 0, ["CC Number": 64, "Minimum": 127, "Maximum": 127]),
    ]
    p.edges += [Edge(0, .clock, 5), Edge(5, .modulation, 6)]
    let e = try Engine(p)
    XCTAssertTrue(e.next().contains { $0.bytes == [176, 64, 127] })
    e.scheduler.pending[p.bar] = [Message(0, 4, [144, 70, 90], 20)]
    p.nodes[0].enabled = false
    XCTAssertTrue(try e.update(p).isEmpty)
    while e.tick < p.bar { _ = e.next() }
    XCTAssertEqual(e.next().map(\.bytes), [[176, 64, 0]])
    XCTAssertTrue(e.stop().isEmpty)
  }

  func testLegacyOutputAndSavedSettings() throws {
    var p = beat()
    XCTAssertTrue(p.nodes.allSatisfy(\.enabled))
    p.nodes[4].values["Enabled"] = 0
    XCTAssertTrue(try Engine(Project.open(p.json())).next().isEmpty)
    p.nodes[4].enabled = true
    p.nodes[2].enabled = false
    let copy = try Project.open(p.json())
    XCTAssertEqual(copy.disabledNodes, [2])
    XCTAssertTrue(try Engine(copy).next().isEmpty)
  }
}
