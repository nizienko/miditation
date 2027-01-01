import AppKit
import MusicEngine
import PatchKit
import SwiftUI

/// A single event surface keeps a drag captured across node boundaries and zoom levels.
struct PatchPointer: NSViewRepresentable {
  let studio: Studio
  func makeNSView(context: NSViewRepresentableContext<PatchPointer>) -> PointerView {
    PointerView(studio)
  }
  func updateNSView(_ view: PointerView, context: NSViewRepresentableContext<PatchPointer>) {}
}

final class PointerView: NSView {
  private let s: Studio
  private enum Action {
    case power(Int)
    case move(Int)
    case pan
    case cable(started: Bool)
  }
  private var action: Action?
  private var down = CGPoint.zero
  private var last = CGPoint.zero
  private var dragged = false
  private var tracking: NSTrackingArea?

  init(_ studio: Studio) {
    s = studio
    super.init(frame: .zero)
  }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let tracking { removeTrackingArea(tracking) }
    let area = NSTrackingArea(
      rect: .zero,
      options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
      owner: self, userInfo: nil)
    addTrackingArea(area)
    tracking = area
  }
  private func location(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }

  override func mouseMoved(with event: NSEvent) {
    let pt = location(event)
    if s.wire != nil {
      s.pointer = pt
      return
    }
    let layout = s.layout
    let jack = layout.jack(at: pt)
    if jack != s.hover { s.hover = jack }
    if layout.powerButton(at: pt) != nil {
      NSCursor.pointingHand.set()
    } else if jack != nil {
      NSCursor.crosshair.set()
    } else {
      NSCursor.arrow.set()
    }
  }
  override func mouseExited(with event: NSEvent) {
    s.hover = nil
    if action == nil { s.pointer = nil }
    NSCursor.arrow.set()
  }

  override func mouseDown(with event: NSEvent) {
    window?.makeFirstResponder(self)
    down = location(event)
    last = down
    dragged = false
    action = nil
    let layout = s.layout
    let jack = layout.jack(at: down)
    if let cable = s.wire {
      if layout.target(at: down, for: cable) != nil || jack == cable.origin {
        action = .cable(started: false)
        s.pointer = down
        return
      }
      s.cancelCable()
      if jack != nil { return }
    }
    if let id = layout.powerButton(at: down) {
      s.selected = id
      action = .power(id)
    } else if let jack {
      s.selected = jack.node
      if event.modifierFlags.contains(.option), jack.side == .input {
        if let edge = s.project.edges.first(where: jack.touches) { s.disconnect(edge) }
        return
      }
      s.wire = Cable(jack, s.project, s.registry)
      s.pointer = down
      action = .cable(started: true)
    } else if let id = layout.node(at: down) {
      s.selected = id
      action = .move(id)
    } else {
      action = .pan
    }
  }

  override func mouseDragged(with event: NSEvent) {
    let pt = location(event)
    guard dragged || hypot(pt.x - down.x, pt.y - down.y) > 3 else { return }
    dragged = true
    let delta = CGSize(width: pt.x - last.x, height: pt.y - last.y)
    last = pt
    switch action {
    case .move: s.dragOffset = CGSize(width: pt.x - down.x, height: pt.y - down.y)
    case .pan: s.pan = CGSize(width: s.pan.width + delta.width, height: s.pan.height + delta.height)
    case .cable: if s.wire != nil { s.pointer = pt }
    case .power, nil: break
    }
  }

  override func mouseUp(with event: NSEvent) {
    defer { action = nil }
    let pt = location(event)
    if case .move(let id) = action {
      if dragged {
        s.dragOffset = CGSize(width: pt.x - down.x, height: pt.y - down.y)
        s.finishMove(id)
      }
      return
    }
    if case .power(let id) = action {
      if !dragged && s.layout.powerButton(at: pt) == id { s.toggleNode(id) }
      return
    }
    guard case .cable(let started) = action, let cable = s.wire else { return }
    if started && !dragged && hypot(pt.x - down.x, pt.y - down.y) <= 3 { return }
    if bounds.contains(pt), let jack = s.layout.target(at: pt, for: cable) {
      s.connect(cable, jack)
    } else {
      s.cancelCable()
    }
  }

  override func cancelOperation(_ sender: Any?) {
    action = nil
    s.dragOffset = .zero
    s.cancelCable()
  }
  override func keyDown(with event: NSEvent) {
    if event.keyCode == 53 { cancelOperation(nil) } else { super.keyDown(with: event) }
  }

  override func menu(for event: NSEvent) -> NSMenu? {
    guard let jack = s.layout.jack(at: location(event)) else { return nil }
    cancelOperation(nil)
    s.selected = jack.node
    let menu = NSMenu()
    let cable = Cable(jack, s.project, s.registry)
    for edge in s.project.edges.filter(jack.touches) {
      let other = jack.side == .input ? edge.from : edge.to
      let item = menu.addItem(
        withTitle: "Disconnect · " + s.blockTitle(other), action: #selector(unplug(_:)),
        keyEquivalent: "")
      item.target = self
      item.representedObject = edge
    }
    if !menu.items.isEmpty { menu.addItem(.separator()) }
    let title = jack.side == .input ? "Connect from" : "Connect to"
    menu.addItem(
      withTitle: title + " · " + jack.port.rawValue.capitalized, action: nil, keyEquivalent: "")
    for target in cable.targets where !s.project.edges.contains(cable.edge(to: target)) {
      let prefix = cable.replacing(target, in: s.project) == nil ? "" : "Replace · "
      let item = menu.addItem(
        withTitle: prefix + s.blockTitle(target.node), action: #selector(plug(_:)),
        keyEquivalent: "")
      item.target = self
      item.representedObject = [jack, target]
    }
    return menu
  }
  @objc private func unplug(_ item: NSMenuItem) {
    if let edge = item.representedObject as? MusicEngine.Edge { s.disconnect(edge) }
  }
  @objc private func plug(_ item: NSMenuItem) {
    if let pair = item.representedObject as? [Jack], pair.count == 2 {
      s.connect(Cable(pair[0], s.project, s.registry), pair[1])
    }
  }
}
