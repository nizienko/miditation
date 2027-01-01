import XCTest

@testable import MusicEngine

final class ControlTests: XCTestCase {
  func testControlRate() throws {
    let e = try Engine(.demo(0))
    var count = 0
    var last = -1.0
    for _ in 0..<384 {
      for m in e.next() where m.bytes[0] == 179 {
        XCTAssertEqual(m.bytes[1], 74)
        XCTAssertGreaterThanOrEqual(e.seconds - last, 0.04999)
        count += 1
        last = e.seconds
      }
    }
    XCTAssertGreaterThan(count, 8)
  }
  func testSolo() throws {
    var p = Project.demo(0)
    let e = try Engine(p)
    _ = e.next()
    p.mix[3].solo = true
    XCTAssertTrue(try e.update(p).contains { $0.channel == 5 })
    for _ in 0..<192 { XCTAssertTrue(e.next().allSatisfy { $0.channel == 3 }) }
  }
  func testMacros() throws {
    for key in macros {
      var p = Project.demo(0)
      p.global[key] = 0
      let a = try Engine(p)
      p.global[key] = 1
      let b = try Engine(p)
      XCTAssertTrue((0..<1536).contains { _ in a.next() != b.next() }, key)
    }
  }
}
