import XCTest

@testable import MusicEngine

final class LiveTests: XCTestCase {
  func testEdit() throws {
    var p = Project.demo(0)
    let e = try Engine(p)
    _ = e.next()
    p.bpm = 80
    XCTAssertTrue(try e.update(p).isEmpty)
    XCTAssertEqual(e.tick, 1)
    p.device = 42
    let off = try e.update(p)
    XCTAssertFalse(off.isEmpty)
    XCTAssertTrue(off.allSatisfy { $0.device == 0 && $0.bytes[0] >> 4 == 8 })
    XCTAssertEqual(e.stop(panic: true).count, 32)
  }
  func testTelemetry() {
    var t = Telemetry()
    t.record([Message(0, 0, [145, 60, 90])], tick: 24)
    XCTAssertEqual(t.pattern[1][1], 90)
  }
}
