import AppKit
import MusicEngine
import SwiftUI
import XCTest

@testable import Miditation

final class InspectorTests: XCTestCase {
  @MainActor
  func testRemovingListenerSourceClearsOnlyItsRules() throws {
    let studio = Studio()
    studio.load(.demo(Project.ensembleStyle))
    studio.selected = 2
    studio.remove()
    XCTAssertNil(studio.project.nodes.first { $0.id == 5 }?.interaction)
    XCTAssertEqual(studio.project.nodes.first { $0.id == 6 }?.interaction?.source, 8)
    XCTAssertNoThrow(try studio.project.json())
  }

  @MainActor
  func testSwitchFromEightChordsToShorterDemos() {
    _ = NSApplication.shared
    let studio = Studio()
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 268, height: 820), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let host = NSHostingView(rootView: Inspector(s: studio).frame(width: 268))
    window.contentView = host
    window.orderBack(nil)
    // Let outgoing lazy rows and parameter bindings update after replacing the project.
    for (style, id) in [
      (Project.ensembleStyle, 5), (Project.ensembleStyle, 6), (4, 5), (0, 1), (5, 1), (6, 22),
      (4, 8),
    ] {
      studio.load(.demo(style))
      studio.selected = id
      RunLoop.main.run(until: Date().addingTimeInterval(0.06))
      host.layoutSubtreeIfNeeded()
      window.displayIfNeeded()
      XCTAssertEqual(studio.node?.id, id)
    }
  }
}
