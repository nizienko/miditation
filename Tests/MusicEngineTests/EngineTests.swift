import XCTest

@testable import MusicEngine

final class EngineTests: XCTestCase {
  func testMeter() {
    var p = Project()
    p.beats = 3
    p.unit = 8
    p.progression = [0, 5, 2, 6].map { Segment($0, 3) }
    XCTAssertEqual(p.bar, 144)
    XCTAssertEqual(p.context(144).index, 1)
    XCTAssertEqual(p.context(576).index, 0)
    p.fixed = true
    XCTAssertEqual(p.context(144).index, 0)
  }
  func testGraph() throws {
    var p = Project()
    p.nodes += [Node("Transpose", 2), Node("Transpose", 3)]
    p.edges = [Edge(2, .notes, 3)]
    _ = try Engine(p)
    p.edges.append(Edge(3, .notes, 2))
    XCTAssertThrowsError(try Engine(p))
    p.edges = [Edge(0, .clock, 2)]
    XCTAssertThrowsError(try Engine(p))
  }
  func testClock() throws {
    var p = Project()
    p.sync = true
    let e = try Engine(p)
    let sink = VirtualReceiver()
    for _ in 0..<96 { sink.send(e.next()) }
    XCTAssertEqual(sink.events.filter { $0.bytes == [248] }.count, 24)
    XCTAssertEqual(sink.events.first?.bytes, [250])
    XCTAssertEqual(e.stop().last?.bytes, [252])
  }
  func testRetrigger() {
    var s = Scheduler()
    let m = Message(0, 1, [144, 60, 99], 10)
    XCTAssertEqual(s.process([m], at: 0).count, 1)
    XCTAssertEqual(s.process([m], at: 5).first?.bytes, [128, 60, 64])
    XCTAssertTrue(s.process([], at: 10).isEmpty)
    XCTAssertEqual(s.release().count, 1)
    XCTAssertTrue(s.release().isEmpty)
  }
}
