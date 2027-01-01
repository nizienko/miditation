#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import MusicEngine
import PatchKit
import XCTest

final class WiringTests: XCTestCase {
  let registry = Registry()
  let drum = Jack(2, .notes, .output)
  let input = Jack(11, .notes, .input)

  func testBothDirectionsAndAtomicReplacement() throws {
    let p = Project.demo(0)
    for (a, b) in [(drum, input), (input, drum)] {
      let cable = Cable(a, p, registry)
      XCTAssertTrue(cable.targets.contains(b))
      XCTAssertEqual(cable.replacing(b, in: p), MusicEngine.Edge(3, .notes, 11))
      let edited = try cable.connect(b, in: p, registry)
      XCTAssertEqual(edited.edges.count, p.edges.count)
      XCTAssertTrue(edited.edges.contains(MusicEngine.Edge(2, .notes, 10)))
      XCTAssertTrue(edited.edges.contains(MusicEngine.Edge(2, .notes, 11)))
      XCTAssertFalse(edited.edges.contains(MusicEngine.Edge(3, .notes, 11)))
      XCTAssertTrue(p.edges.contains(MusicEngine.Edge(3, .notes, 11)))
    }
  }

  func testNoInvalidOrCyclicTargets() throws {
    var p = Project()
    p.nodes += [Node("Transpose", 2), Node("Transpose", 3), Node("Transpose", 4)]
    p.edges = [MusicEngine.Edge(2, .notes, 3), MusicEngine.Edge(3, .notes, 4)]
    let end = Jack(4, .notes, .output)
    let start = Jack(2, .notes, .input)
    XCTAssertTrue(Cable(end, p, registry).targets.isEmpty)
    XCTAssertTrue(Cable(start, p, registry).targets.isEmpty)
    XCTAssertThrowsError(try Cable(end, p, registry).connect(start, in: p, registry))
    let demo = Project.demo(0)
    let cable = Cable(drum, demo, registry)
    for invalid in [Jack(5, .clock, .input), Jack(3, .notes, .output), Jack(2, .notes, .input)] {
      XCTAssertFalse(cable.targets.contains(invalid))
      XCTAssertThrowsError(try cable.connect(invalid, in: demo, registry))
    }
    XCTAssertTrue(Cable(Jack(10, .midi, .output), demo, registry).targets.isEmpty)
  }

  func testPortRowsAndWideDropZoneAtDifferentScales() {
    let p = Project.demo(0)
    let cable = Cable(drum, p, registry)
    for zoom in [0.25, 0.76, 1.0, 1.6] {
      let layout = PatchLayout(
        p, registry, zoom: zoom, pan: CGSize(width: -52, height: 87), selected: 2)
      for jack in [input, drum, Jack(5, .modulation, .input), Jack(5, .harmony, .input)] {
        let pt = layout.point(jack)
        XCTAssertEqual(layout.jack(at: pt), jack)
        let label = CGPoint(x: pt.x + (jack.side == .input ? 50 : -50) * zoom, y: pt.y)
        XCTAssertEqual(layout.jack(at: label), jack)
      }
      let rect = layout.frame(11)
      let button = CGPoint(x: rect.minX + 15 * zoom, y: rect.minY + 15 * zoom)
      XCTAssertEqual(layout.powerButton(at: button), 11)
      XCTAssertNil(layout.powerButton(at: CGPoint(x: rect.midX, y: button.y)))
      XCTAssertNil(layout.powerButton(at: layout.point(input)))
      XCTAssertEqual(layout.target(at: CGPoint(x: rect.midX, y: rect.minY + 5), for: cable), input)
      XCTAssertEqual(layout.target(at: CGPoint(x: rect.minX - 9, y: rect.midY), for: cable), input)
      XCTAssertNil(layout.target(at: layout.point(Jack(3, .clock, .input)), for: cable))
      XCTAssertNil(layout.target(at: CGPoint(x: -800, y: -800), for: cable))
    }
  }

  func testSelectedNodeOccludesHiddenPorts() {
    var p = Project.demo(0)
    p.nodes.append(Node("Transpose", 45, 610, 146))
    let layout = PatchLayout(p, registry, zoom: 1, pan: .zero, selected: 45)
    let pt = layout.point(input)
    XCTAssertEqual(layout.jack(at: pt), Jack(45, .notes, .input))
    XCTAssertEqual(layout.target(at: pt, for: Cable(drum, p, registry)), Jack(45, .notes, .input))
  }
}
