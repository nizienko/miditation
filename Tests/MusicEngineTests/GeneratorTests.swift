import XCTest

@testable import MusicEngine

final class GeneratorTests: XCTestCase {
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
