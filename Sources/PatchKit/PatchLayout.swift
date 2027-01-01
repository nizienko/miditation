import Foundation
import MusicEngine

#if canImport(CoreGraphics)
  import CoreGraphics
#endif

/// Drawing and pointer hit testing share one transform in canvas coordinates.
package struct PatchLayout {
  package static let width: CGFloat = 220, height: CGFloat = 110, header: CGFloat = 30
  package static let body = height - header
  package static let radius: CGFloat = 6
  package let zoom: CGFloat
  private let registry: Registry
  private let nodes: [Node]
  private let frames: [Int: CGRect]
  private let kinds: [Int: String]

  package init(
    _ p: Project, _ registry: Registry, zoom: CGFloat, pan: CGSize, selected: Int,
    dragOffset: CGSize = .zero
  ) {
    self.zoom = zoom
    self.registry = registry
    nodes = p.nodes.filter { $0.id == selected } + p.nodes.reversed().filter { $0.id != selected }
    let group = p.nodes.first { $0.id == selected }?.group ?? 0
    kinds = Dictionary(uniqueKeysWithValues: p.nodes.map { ($0.id, $0.kind) })
    frames = Dictionary(
      uniqueKeysWithValues: p.nodes.map { n in
        let moving = n.id == selected || (group != 0 && n.group == group)
        return (
          n.id,
          CGRect(
            x: n.x * zoom + pan.width + (moving ? dragOffset.width : 0),
            y: n.y * zoom + pan.height + (moving ? dragOffset.height : 0), width: Self.width * zoom,
            height: Self.height * zoom)
        )
      })
  }
  package func frame(_ id: Int) -> CGRect { frames[id] ?? .zero }
  package func node(at pt: CGPoint) -> Int? { nodes.first { frame($0.id).contains(pt) }?.id }
  package func powerButton(at pt: CGPoint) -> Int? {
    guard let id = node(at: pt) else { return nil }
    let rect = frame(id)
    let side = Self.header * zoom
    return pt.x < rect.minX + side && pt.y < rect.minY + side ? id : nil
  }
  private func ports(_ kind: String, _ side: Side) -> [MusicEngine.Port] {
    side == .input ? registry.inputs(kind) : registry.outputs(kind)
  }
  package func point(_ jack: Jack) -> CGPoint {
    guard let kind = kinds[jack.node] else { return .zero }
    let list = ports(kind, jack.side)
    guard let row = list.firstIndex(of: jack.port) else { return .zero }
    let rect = frame(jack.node)
    let x = jack.side == .input ? rect.minX + Self.radius * zoom : rect.maxX - Self.radius * zoom
    let offset = (CGFloat(row) + 0.5) * Self.body / CGFloat(list.count)
    return CGPoint(x: x, y: rect.minY + (Self.header + offset) * zoom)
  }

  package func jack(at pt: CGPoint) -> Jack? {
    let top = node(at: pt)
    for n in nodes where top == nil || top == n.id {
      let rect = frame(n.id)
      guard rect.insetBy(dx: -10, dy: 0).contains(pt) else { continue }
      let y = (pt.y - rect.minY) / zoom - Self.header
      guard y >= 0 else { continue }
      let side: Side = pt.x < rect.midX ? .input : .output
      let list = ports(n.kind, side)
      let row = Int(y * CGFloat(list.count) / Self.body)
      guard list.indices.contains(row), list[row] != .midi else { return nil }
      return Jack(n.id, list[row], side)
    }
    return nil
  }

  package func target(at pt: CGPoint, for cable: Cable) -> Jack? {
    if let top = node(at: pt) { return cable.targets.first { $0.node == top } }
    // Use screen points so snapping is still useful at overview scale.
    return cable.targets.compactMap { jack -> (Jack, CGFloat)? in
      let rect = frame(jack.node)
      if pt.y >= rect.minY && pt.y <= rect.maxY {
        let gap = min(abs(pt.x - rect.minX), abs(pt.x - rect.maxX))
        if gap <= 12 { return (jack, gap) }
      }
      let anchor = point(jack)
      let d = hypot(pt.x - anchor.x, pt.y - anchor.y)
      return d <= 20 ? (jack, d) : nil
    }.min { $0.1 < $1.1 }?.0
  }
}
