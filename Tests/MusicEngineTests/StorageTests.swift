import XCTest

@testable import MusicEngine

final class StorageTests: XCTestCase {
  func testRoundTrip() throws {
    XCTAssertEqual(Project.styles.count, 8)
    for i in Project.styles.indices {
      let p = Project.demo(i)
      let copy = try Project.open(p.json())
      XCTAssertEqual(try p.json(), try copy.json())
      let data = try copy.midi(bars: 2)
      XCTAssertEqual(Array(data.prefix(14)), [77, 84, 104, 100, 0, 0, 0, 6, 0, 1, 0, 17, 0, 96])
      var cursor = 14
      for _ in 0..<17 {
        XCTAssertEqual(Array(data[cursor..<cursor + 4]), [77, 84, 114, 107])
        let len = data[cursor + 4..<cursor + 8].reduce(0) { $0 * 256 + Int($1) }
        cursor += 8 + len
        XCTAssertEqual(Array(data[cursor - 3..<cursor]), [255, 47, 0])
      }
      XCTAssertEqual(cursor, data.count)
    }
  }
  func testInvalid() throws {
    var p = Project()
    p.progression = []
    XCTAssertThrowsError(try Project.open(JSONEncoder().encode(p)))
  }
}
