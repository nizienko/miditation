import AppKit
import MusicEngine
import PatchKit
import SwiftUI
import XCTest

@testable import Miditation

final class PointerTests: XCTestCase {
  @MainActor
  func testPointerRoutingInPatchWindow() throws {
    _ = NSApplication.shared
    let studio = Studio()
    studio.zoom = 0.85
    studio.pan = CGSize(width: 23, height: 11)
    let size = NSRect(x: 0, y: 0, width: 900, height: 880)
    let window = NSWindow(contentRect: size, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let host = NSHostingView(rootView: Patch(s: studio))
    window.contentView = host
    window.orderFront(nil)
    host.layoutSubtreeIfNeeded()
    window.displayIfNeeded()
    let source = studio.layout.point(Jack(2, .notes, .output))
    let input = studio.layout.point(Jack(11, .notes, .input))
    let body = studio.layout.frame(11)
    let drop = CGPoint(x: body.midX, y: body.minY + 6)
    let local =
      host.isFlipped ? source : CGPoint(x: source.x, y: host.bounds.height - source.y)
    let hit = host.hitTest(host.convert(local, to: host.superview))
    let view = try XCTUnwrap(hit as? PointerView)
    @MainActor func event(
      _ type: NSEvent.EventType, _ pt: CGPoint, _ flags: NSEvent.ModifierFlags = []
    )
      -> NSEvent
    {
      NSEvent.mouseEvent(
        with: type, location: view.convert(pt, to: nil), modifierFlags: flags,
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil,
        eventNumber: 1, clickCount: 1, pressure: 1)!
    }
    let initial = studio.project.edges
    view.mouseDown(with: event(.leftMouseDown, source))
    view.mouseDragged(with: event(.leftMouseDragged, drop))
    XCTAssertEqual(studio.project.edges, initial)
    XCTAssertEqual(studio.wire?.origin, Jack(2, .notes, .output))
    view.mouseUp(with: event(.leftMouseUp, drop))
    let changed = MusicEngine.Edge(2, .notes, 11)
    XCTAssertTrue(studio.project.edges.contains(changed))
    XCTAssertNil(studio.wire)

    view.mouseDown(with: event(.leftMouseDown, input))
    view.mouseUp(with: event(.leftMouseUp, input))
    XCTAssertTrue(studio.project.edges.contains(changed))
    view.cancelOperation(nil)
    XCTAssertNil(studio.wire)
    XCTAssertTrue(studio.project.edges.contains(changed))

    let back = studio.layout.point(Jack(3, .notes, .output))
    for point in [input, back] {
      view.mouseDown(with: event(.leftMouseDown, point))
      view.mouseUp(with: event(.leftMouseUp, point))
    }
    XCTAssertEqual(studio.project.edges, initial)
    view.mouseDown(with: event(.leftMouseDown, input))
    view.mouseDragged(with: event(.leftMouseDragged, .zero))
    view.mouseUp(with: event(.leftMouseUp, .zero))
    XCTAssertEqual(studio.project.edges, initial)
    let menu = try XCTUnwrap(view.menu(for: event(.rightMouseDown, input)))
    XCTAssertTrue(menu.items.contains { $0.title.hasPrefix("Disconnect") })
    view.mouseDown(with: event(.leftMouseDown, input, .option))
    view.mouseUp(with: event(.leftMouseUp, input, .option))
    XCTAssertFalse(studio.project.edges.contains(MusicEngine.Edge(3, .notes, 11)))
  }
}
