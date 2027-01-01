import XCTest

@testable import MusicEngine

final class SafetyTests: XCTestCase {
  func testScaleCoverage() {
    let c = Project().context(0)
    XCTAssertEqual(c.scale.last, c.scale.first! + 24)
  }
  func testPedal() throws {
    var p = Project.demo(0)
    let i = try XCTUnwrap(p.nodes.firstIndex { $0.kind == "MIDI CC Output" })
    p.nodes[i].values["CC Number"] = 64
    let e = try Engine(p)
    XCTAssertTrue(e.next().contains { $0.bytes == [179, 64, 67] })
    p.nodes[i].values["CC Number"] = 74
    XCTAssertTrue(try e.update(p).contains { $0.bytes == [179, 64, 0] })
  }
  func testLiveTransport() {
    let sink = VirtualReceiver()
    let ready = expectation(description: "Realtime tick")
    var waiting = true
    let player = Player(
      send: {
        sink.send($0)
        return nil
      },
      report: { t, playing, _ in
        if playing && t.tick >= 6 && waiting {
          waiting = false
          ready.fulfill()
        }
      })
    let p = Project.demo(0)
    player.play(p)
    wait(for: [ready], timeout: 3)
    player.stop(p)
    let attacks = sink.events.filter { $0.bytes[0] >> 4 == 9 }
    XCTAssertFalse(attacks.isEmpty)
    XCTAssertEqual(attacks.count, sink.events.filter { $0.bytes[0] >> 4 == 8 }.count)
  }
  func testStressMelody() throws {
    var p = Project.demo(0)
    p.seed = 3
    let i = try XCTUnwrap(p.nodes.firstIndex { $0.kind == "Melody" })
    p.nodes[i].values = [
      "Range": 7, "Density": 1, "Variation": 1, "Motif Length": 32, "Complexity": 1,
    ]
    p.global["Complexity"] = 1
    let e = try Engine(p)
    for _ in 0..<3072 {
      for m in e.next() where m.bytes[0] == 150 { XCTAssertTrue((60...67).contains(m.bytes[1])) }
    }
  }
}
