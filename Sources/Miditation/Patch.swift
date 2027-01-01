import MusicEngine
import PatchKit
import SwiftUI

struct Patch: View {
  @ObservedObject var s: Studio

  var body: some View {
    let layout = s.layout
    let target = s.wire.flatMap { cable in s.pointer.flatMap { layout.target(at: $0, for: cable) } }
    GeometryReader { geo in
      ZStack(alignment: .topLeading) {
        background(layout, target)
        ForEach(s.project.nodes) { n in
          let rect = layout.frame(n.id)
          card(n, target)
            .scaleEffect(s.zoom)
            .position(x: rect.midX, y: rect.midY)
            .zIndex(s.selected == n.id ? 2 : 1)
        }
        if let cable = s.wire, let pointer = s.pointer {
          preview(layout, cable, pointer, target).zIndex(3)
        }
        PatchPointer(studio: s).frame(maxWidth: .infinity, maxHeight: .infinity).zIndex(4)
      }
      .frame(width: geo.size.width, height: geo.size.height)
      .background(Color.desk).clipped()
      .overlay(alignment: .bottomLeading) { controls(geo.size) }
      .overlay(alignment: .bottomTrailing) {
        if let cable = s.wire { hint(cable, target).allowsHitTesting(false) }
      }
      .onDisappear { s.cancelCable() }
    }
  }

  private func controls(_ size: CGSize) -> some View {
    HStack {
      Button("Fit") {
        let xs = s.project.nodes.map(\.x)
        let ys = s.project.nodes.map(\.y)
        let left = xs.min() ?? 0
        let top = ys.min() ?? 0
        let w = (xs.max() ?? 0) - left + PatchLayout.width
        let h = (ys.max() ?? 0) - top + PatchLayout.height
        s.zoom = max(0.25, min(1, min((size.width - 36) / w, (size.height - 84) / h)))
        s.pan = CGSize(width: 18 - left * s.zoom, height: 18 - top * s.zoom)
      }
      Slider(value: $s.zoom, in: 0.25...1.6).frame(width: 90)
      Text("\(Int(s.zoom*100))%").monospacedDigit()
      if s.wire != nil { Button("Cancel") { s.cancelCable() }.keyboardShortcut(.cancelAction) }
    }.padding(9).background(.regularMaterial, in: Capsule()).padding(12)
  }

  private func hint(_ cable: Cable, _ target: Jack?) -> some View {
    let color = tintFor(cable.origin.port)
    let available = cable.targets.count
    let replacing = target.flatMap { cable.replacing($0, in: s.project) }
    return VStack(alignment: .trailing, spacing: 3) {
      Text(cable.origin.port.rawValue.uppercased()).font(.caption.bold()).foregroundStyle(color)
      if let target {
        let exists = s.project.edges.contains(cable.edge(to: target))
        let verb = exists ? "Connected" : (replacing == nil ? "Connect" : "Replace")
        Text(verb + " · " + s.blockTitle(target.node))
      } else {
        Text(available == 0 ? "No compatible blocks" : "Choose a highlighted block")
      }
    }.font(.callout).padding(10).background(
      .regularMaterial, in: RoundedRectangle(cornerRadius: 10)
    ).padding(12)
  }

  private func curve(_ start: CGPoint, _ end: CGPoint) -> Path {
    let d = max(38, abs(end.x - start.x) * 0.46)
    var path = Path()
    path.move(to: start)
    path.addCurve(
      to: end, control1: CGPoint(x: start.x + d, y: start.y),
      control2: CGPoint(x: end.x - d, y: end.y))
    return path
  }

  private func background(_ layout: PatchLayout, _ target: Jack?) -> some View {
    Canvas { ctx, size in
      let grid = 24 * s.zoom
      var dots = Path()
      for x in stride(
        from: s.pan.width.truncatingRemainder(dividingBy: grid), to: size.width, by: grid)
      {
        for y in stride(
          from: s.pan.height.truncatingRemainder(dividingBy: grid), to: size.height, by: grid)
        {
          dots.addEllipse(in: CGRect(x: x, y: y, width: 1.6, height: 1.6))
        }
      }
      ctx.fill(dots, with: .color(.white.opacity(0.13)))
      let old = target.flatMap { s.wire?.replacing($0, in: s.project) }
      for e in s.project.edges {
        let start = layout.point(Jack(e.from, e.port, .output))
        let end = layout.point(Jack(e.to, e.port, .input))
        let path = curve(start, end)
        let active = s.playing && s.live.tick - (s.live.activity[e.from] ?? -100) < 14
        let focus = s.wire?.origin ?? s.hover
        let related = focus?.touches(e) ?? (e.from == s.selected || e.to == s.selected)
        let alpha = related ? 0.94 : (focus == nil ? (active ? 0.72 : 0.42) : 0.16)
        if old == e {
          ctx.stroke(path, with: .color(.orange), style: StrokeStyle(lineWidth: 2, dash: [4, 5]))
        } else {
          ctx.stroke(
            path, with: .color(tintFor(e.port).opacity(alpha)),
            lineWidth: related ? 3 : (active ? 2.4 : 1.6))
        }
      }
    }
  }

  private func preview(_ layout: PatchLayout, _ cable: Cable, _ pointer: CGPoint, _ target: Jack?)
    -> some View
  {
    Canvas { ctx, _ in
      let start = layout.point(cable.origin)
      let end = target.map(layout.point) ?? pointer
      let path = cable.origin.side == .output ? curve(start, end) : curve(end, start)
      let color = tintFor(cable.origin.port)
      ctx.stroke(path, with: .color(.black.opacity(0.55)), lineWidth: 6)
      ctx.stroke(
        path, with: .color(color),
        style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: target == nil ? [7, 5] : []))
      let ring = Path(ellipseIn: CGRect(x: end.x - 8, y: end.y - 8, width: 16, height: 16))
      ctx.stroke(ring, with: .color(color), lineWidth: 2)
    }.allowsHitTesting(false)
  }

  private func card(_ n: Node, _ target: Jack?) -> some View {
    let active = s.playing && s.live.tick - (s.live.activity[n.id] ?? -100) < 16
    let match = s.wire?.targets.first { $0.node == n.id }
    let hot = target?.node == n.id
    let border =
      match.map { tintFor($0.port) }
      ?? (s.selected == n.id ? Color.mintSignal : Color.white.opacity(0.16))
    let dim = s.wire != nil && match == nil && s.wire?.origin.node != n.id
    return VStack(spacing: 0) {
      HStack(spacing: 6) {
        Circle().fill(active ? Color.mintSignal : Color.gray).frame(width: 7, height: 7)
        Text(n.kind).bold()
        Spacer()
        Text(detail(n)).foregroundStyle(Color.mintSignal).monospacedDigit()
      }.padding(.horizontal, 10).frame(height: PatchLayout.header).background(
        Color.white.opacity(0.05))
      HStack(alignment: .top, spacing: 0) {
        column(n, .input, target)
        column(n, .output, target)
      }.frame(height: PatchLayout.body)
    }.frame(width: PatchLayout.width, height: PatchLayout.height)
      .background(Color.panel, in: RoundedRectangle(cornerRadius: 10))
      .overlay(RoundedRectangle(cornerRadius: 10).fill(border.opacity(hot ? 0.13 : 0)))
      .overlay(RoundedRectangle(cornerRadius: 10).stroke(border, lineWidth: hot ? 3 : 1.5))
      .shadow(color: border.opacity(hot ? 0.52 : 0), radius: 9)
      .opacity(dim ? 0.45 : 1)
  }

  private func detail(_ n: Node) -> String {
    if n.kind == "Clock" { return "\(Int(s.project.bpm))" }
    if n.kind == "Harmony" { return s.context.name }
    if s.registry.category(n.kind) == .output { return "CH \(Int(n.values["Channel"] ?? 1))" }
    if n.kind == "Drum" {
      return ["Kick", "Clap", "Hat", "Perc"][Int(n.values["Instrument"] ?? 0)]
    }
    return n.group == 0 ? "#\(n.id)" : "G\(n.group)"
  }

  private func column(_ n: Node, _ side: Side, _ target: Jack?) -> some View {
    let output = side == .output
    let ports = output ? s.registry.outputs(n.kind) : s.registry.inputs(n.kind)
    return VStack(spacing: 0) {
      ForEach(ports, id: \.self) { port in
        let jack = Jack(n.id, port, side)
        let hot = jack == target || jack == s.wire?.origin || (s.wire == nil && s.hover == jack)
        let valid = s.wire?.targets.contains(jack) == true
        let connected = s.project.edges.contains(where: jack.touches)
        let color = tintFor(port)
        HStack(spacing: 6) {
          if output {
            Spacer(minLength: 0)
            Text(port.rawValue)
          }
          if port == .midi {
            Image(systemName: "arrow.up.right").foregroundStyle(color)
          } else {
            Circle().fill(connected || hot ? color : Color.desk)
              .overlay(Circle().strokeBorder(color, lineWidth: 2))
              .frame(width: 12, height: 12)
              .shadow(color: color.opacity(hot ? 0.9 : 0), radius: 4)
          }
          if !output {
            Text(port.rawValue)
            Spacer(minLength: 0)
          }
        }.font(.system(size: 12, weight: .medium, design: .monospaced))
          .frame(height: PatchLayout.body / CGFloat(ports.count))
          .background(
            color.opacity(hot ? 0.32 : (valid ? 0.16 : 0)), in: RoundedRectangle(cornerRadius: 6)
          )
          .opacity(s.wire != nil && !valid && !hot ? 0.48 : 1)
      }
    }.frame(width: PatchLayout.width / 2, height: PatchLayout.body)
  }
}
