import XCTest

@testable import MusicEngine

final class RoutingTests: XCTestCase {
  func testPadAdaptsToLiveKey() throws {
    var p = Project.demo(0)
    let e = try Engine(p)
    _ = e.next()
    p.key = 2
    XCTAssertEqual(try e.update(p).filter { $0.bytes[0] == 133 }.count, 3)
    let chord = e.next().filter { $0.bytes[0] == 149 }.map { Int($0.bytes[1]) % 12 }
    XCTAssertEqual(Set(chord), Set([2, 5, 9]))
  }
  func testSilentMissingRhythmClock() throws {
    var p = Project.demo(3)
    p.edges.removeAll { $0.to == 22 }
    let e = try Engine(p)
    for _ in 0..<384 { XCTAssertFalse(e.next().contains { $0.bytes[0] == 146 }) }
  }
  func testProgramAndTranspose() throws {
    var p = Project.demo(0)
    let i = try XCTUnwrap(p.nodes.firstIndex { $0.id == 10 })
    p.nodes[i].values = ["Channel": 16, "Program": 32, "Transpose": 7]
    let e = try Engine(p)
    let messages = e.next()
    XCTAssertTrue(messages.contains { $0.bytes == [207, 32] })
    XCTAssertTrue(messages.contains { $0.bytes.prefix(2) == [159, 67] })
    XCTAssertFalse(e.next().contains { $0.bytes[0] == 207 })
    XCTAssertTrue(e.stop().contains { $0.bytes == [143, 67, 64] })
  }
  func testUnplug() throws {
    var p = Project.demo(0)
    let e = try Engine(p)
    _ = e.next()
    p.edges.removeAll { $0.to == 15 }
    let released = try e.update(p)
    XCTAssertTrue(released.allSatisfy { $0.channel == 5 })
    XCTAssertEqual(released.count, 3)
  }
}
