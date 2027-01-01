import XCTest

@testable import MusicEngine

final class PatternTests: XCTestCase {
  private func patch(_ kind: String, _ values: [String: Double]) -> Project {
    var p = Project()
    p.key = 0
    p.mode = 0
    p.fixed = true
    p.nodes += [Node(kind, 2, 0, 0, values), Node("MIDI Output", 3)]
    p.edges = [Edge(0, .clock, 2), Edge(2, .notes, 3)]
    if kind != "Drum" { p.edges.append(Edge(1, kind == "Arpeggiator" ? .chord : .harmony, 2)) }
    return p
  }

  private func notes(_ p: Project, ticks: Int = 384) throws -> [(tick: Int, pitch: Int)] {
    let e = try Engine(p)
    var result = [(Int, Int)]()
    for t in 0..<ticks {
      for m in e.next() where m.bytes[0] == 144 { result.append((t, Int(m.bytes[1]))) }
    }
    return result
  }

  func testPatternMenusRotationAndPreview() throws {
    let registry = Registry()
    for (kind, key, total) in [("Drum", "Rhythm Pattern", 19), ("Bass", "Rhythm", 12)] {
      let choices = try XCTUnwrap(registry.params(kind).first { $0.name == key }).choices
      XCTAssertEqual(choices.count, total)
      var grids = Set<[Bool]>()
      for i in choices.indices {
        var p = patch(kind, [key: Double(i), kind == "Drum" ? "Variation" : "Syncopation": 0])
        let grid = registry.rhythmPreview(p.nodes[2], project: p, step: 0)
        XCTAssertTrue(grids.insert(grid).inserted)
        p.nodes[2].values["Rotation"] = 5
        let actual = try notes(p).map { $0.tick / 24 }
        XCTAssertEqual(actual, (0..<16).filter { grid[($0 + 11) % 16] })
        XCTAssertFalse(actual.isEmpty)
      }
    }
  }

  func testPulseCountsAndRotationIncludingShortCycles() {
    let registry = Registry()
    let p = Project()
    for algorithm in PulseGrid.algorithms.indices {
      for count in [1, 2, 3, 7, 16, 31, 64] {
        for hits in [0, 1, count / 2, count, 64] {
          var n = Node(
            "Euclidean Rhythm", 22, 0, 0,
            [
              "Steps": Double(count), "Hits": Double(hits), "Algorithm": Double(algorithm),
            ])
          let base = registry.rhythmPreview(n, project: p, step: 0)
          XCTAssertEqual(base.filter { $0 }.count, min(count, hits))
          n.values["Rotation"] = 63
          let rotated = registry.rhythmPreview(n, project: p, step: 0)
          for i in 0..<count { XCTAssertEqual(base[i], rotated[(i + 63) % count]) }
        }
      }
    }
  }

  func testScatterRefreshMatchesExternalRhythmAndReplay() throws {
    var p = patch("Drum", ["Rhythm Pattern": 6])
    let n = Node(
      "Euclidean Rhythm", 4, 0, 0,
      [
        "Steps": 13, "Hits": 5, "Algorithm": 3, "Refresh": 2, "Seed": 57,
      ])
    p.nodes.append(n)
    p.edges += [Edge(0, .clock, 4), Edge(4, .rhythm, 2)]
    let registry = Registry()
    let grids = (0..<4).map { registry.rhythmPreview(n, project: p, step: 13 * $0) }
    XCTAssertEqual(grids[0], grids[1])
    XCTAssertTrue(grids[1] != grids[2])
    let grid = grids.flatMap { $0 }
    let ticks = try notes(p, ticks: 52 * 24).map(\.tick)
    XCTAssertEqual(ticks, grid.indices.filter { grid[$0] }.map { $0 * 24 })
    XCTAssertEqual(try p.midi(bars: 4), try Project.open(p.json()).midi(bars: 4))
    p.nodes[4].values["Probability"] = 0
    XCTAssertTrue(try notes(p).isEmpty)
  }

  func testBassFollowsAcceptedPulsesAndResetsOnChordChange() throws {
    var p = patch("Bass", ["Line": 1, "Octave Variation": 0])
    p.fixed = false
    p.progression = [Segment(0, 2, quality: .diminished), Segment(3, 2)]
    p.nodes.append(Node("Euclidean Rhythm", 4, 0, 0, ["Steps": 8, "Hits": 3]))
    p.edges += [Edge(0, .clock, 4), Edge(4, .rhythm, 2)]
    XCTAssertEqual(try notes(p).map(\.pitch), [36, 42, 36, 41, 48, 41])
    p.nodes[2].values["Line"] = 3
    XCTAssertEqual(try notes(p).map(\.pitch), [36, 39, 42, 41, 45, 48])
    p.nodes[2].values["Line"] = 4
    XCTAssertEqual(try notes(p).map(\.pitch), [36, 36, 42, 41, 41, 33])
  }

  func testArpOrdersAndShuffleWithoutReplacement() throws {
    var p = patch("Arpeggiator", ["Octaves": 1, "Variation": 0])
    p.progression = [Segment(0, quality: .major7)]
    for (i, expected) in [
      [48, 59, 52, 55], [55, 52, 59, 48], [48, 52, 48, 55], [59, 55, 59, 52],
    ].enumerated() {
      p.nodes[2].values["Direction"] = Double(4 + i)
      XCTAssertEqual(try notes(p, ticks: 96).map(\.pitch), expected)
    }
    p.nodes[2].values["Direction"] = 8
    let pitches = try notes(p).map(\.pitch)
    for start in stride(from: 0, to: 16, by: 4) {
      XCTAssertEqual(pitches[start..<(start + 4)].sorted(), [48, 52, 55, 59])
    }
    XCTAssertEqual(pitches, try notes(p).map(\.pitch))
  }

  func testRhythmicSubdivisions() throws {
    for kind in ["Arpeggiator", "Melody"] {
      for (i, rate) in [96, 48, 24, 12, 64, 32, 16, 72, 36].enumerated() {
        var p = patch(kind, ["Rate": Double(i)])
        if kind == "Melody" { p.nodes[2].values["Density"] = 1 }
        XCTAssertEqual(try notes(p).map(\.tick), Array(stride(from: 0, to: 384, by: rate)))
      }
    }
  }

  func testMelodicContoursStayInRangeAndRepeat() throws {
    var contours = Set<[Int]>()
    for i in Frame.melodies.indices {
      var p = patch(
        "Melody",
        [
          "Algorithm": Double(i), "Range": 24, "Density": 1, "Repetition": 1,
          "Motif Length": 8, "Variation": 0,
        ])
      let melody = try notes(p, ticks: 768).map(\.pitch)
      XCTAssertEqual(melody.count, 16)
      XCTAssertEqual(Array(melody.prefix(8)), Array(melody.suffix(8)))
      XCTAssertTrue(contours.insert(melody).inserted)
      XCTAssertTrue(melody.allSatisfy { (60...84).contains($0) && [0, 4, 7].contains($0 % 12) })
      p.nodes[2].values["Range"] = 7
      p.nodes[2].values["Octave"] = 6
      p.global["Tension"] = 1
      let narrow = try notes(p).map(\.pitch)
      XCTAssertTrue(
        narrow.allSatisfy { (84...91).contains($0) && [0, 2, 4, 5, 7].contains($0 % 12) })
      for j in [0, 7] { XCTAssertTrue([0, 4, 7].contains(narrow[j] % 12)) }
    }
  }

  func testExtendedPadVoicings() throws {
    for (i, expected) in [[55, 60, 64], [40, 48, 55], [36, 52, 67]].enumerated() {
      let p = patch("Pad", ["Voicing": Double(4 + i)])
      XCTAssertEqual(try notes(p).map(\.pitch), expected)
    }
  }

  func testOldModulationRangesSurviveUntilUnlinked() throws {
    var p = patch("Arpeggiator", [:])
    p.nodes[2].links["Direction"] = "Energy"
    p.nodes[2].target = "Rate"
    p.nodes[2].legacyChoices = nil
    p.global["Energy"] = 1
    p = try Project.open(p.json())
    p = try Project.open(p.json())
    let old = RenderNode(p.nodes[2], p, Registry())
    XCTAssertEqual(old.values["Direction"], 3)
    XCTAssertEqual(old.target?.range.upperBound, 3)
    p.nodes[2].links.removeAll()
    p.nodes[2].target = ""
    p.nodes[2].links["Direction"] = "Energy"
    p.nodes[2].target = "Rate"
    let expanded = RenderNode(p.nodes[2], p, Registry())
    XCTAssertEqual(expanded.values["Direction"], 8)
    XCTAssertEqual(expanded.target?.range.upperBound, 8)
  }
}
