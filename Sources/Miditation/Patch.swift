import MusicEngine
import PatchKit
import SwiftUI

struct Patch: View {
  @Bindable var s: Studio

  var body: some View {
    let layout = s.layout
    let target = s.wire.flatMap { cable in s.pointer.flatMap { layout.target(at: $0, for: cable) } }
    GeometryReader { geo in
      ZStack(alignment: .topLeading) {
        GridDots(zoom: s.zoom, pan: s.pan)
        Cables(s: s, layout: layout, target: target)
        ForEach(s.project.nodes) { n in
          let rect = layout.frame(n.id)
          Card(s: s, n: n, target: target?.node == n.id ? target : nil)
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
      .onDisappear {
        s.cancelCable()
        s.dragOffset = .zero
      }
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

}

private struct GridDots: View {
  let zoom: CGFloat
  let pan: CGSize
  var body: some View {
    Canvas { ctx, size in
      let grid = 24 * zoom
      var dots = Path()
      for x in stride(
        from: pan.width.truncatingRemainder(dividingBy: grid), to: size.width, by: grid)
      {
        for y in stride(
          from: pan.height.truncatingRemainder(dividingBy: grid), to: size.height, by: grid)
        {
          dots.addEllipse(in: CGRect(x: x, y: y, width: 1.6, height: 1.6))
        }
      }
      ctx.fill(dots, with: .color(.white.opacity(0.13)))
    }
  }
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
private struct Cables: View {
  let s: Studio
  let layout: PatchLayout
  let target: Jack?

  var body: some View {
    let old = target.flatMap { s.wire?.replacing($0, in: s.project) }
    let focus = s.wire?.origin ?? s.hover
    let edges = s.project.edges
    let selected = s.selected
    let playing = s.playing
    let live = s.live
    Canvas { ctx, _ in
      for e in edges {
        let start = layout.point(Jack(e.from, e.port, .output))
        let end = layout.point(Jack(e.to, e.port, .input))
        let path = curve(start, end)
        let active = playing && live.tick - (live.activity[e.from] ?? -100) < 14
        let related = focus?.touches(e) ?? (e.from == selected || e.to == selected)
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

}

private struct ActivityLight: View {
  let s: Studio
  let id: Int
  let enabled: Bool

  var body: some View {
    let active = enabled && s.playing && s.live.tick - (s.live.activity[id] ?? -100) < 16
    Circle().fill(active ? Color.mintSignal : Color.gray).frame(width: 7, height: 7)
  }
}

private struct Card: View {
  let s: Studio
  let n: Node
  let target: Jack?

  var body: some View {
    let enabled = s.isEnabled(n)
    let pending = enabled != n.enabled
    let match = s.wire?.targets.first { $0.node == n.id }
    let hot = target?.node == n.id
    let border =
      match.map { tintFor($0.port) }
      ?? (s.selected == n.id ? Color.mintSignal : Color.white.opacity(0.16))
    let dim = s.wire != nil && match == nil && s.wire?.origin.node != n.id
    return VStack(spacing: 0) {
      HStack(spacing: 4) {
        Button {
          s.toggleNode(n.id)
        } label: {
          Image(systemName: "power").font(.system(size: 14, weight: .bold))
            .foregroundStyle(pending ? Color.orange : (enabled ? Color.mintSignal : Color.gray))
            .frame(width: PatchLayout.header, height: PatchLayout.header)
        }.buttonStyle(.plain)
          .accessibilityLabel("Toggle \(n.kind) #\(n.id)")
          .accessibilityValue(
            pending ? (n.enabled ? "On next bar" : "Off next bar") : (enabled ? "On" : "Off"))
        Text(n.kind).bold().lineLimit(1).minimumScaleFactor(0.8)
        Spacer(minLength: 0)
        if pending {
          Label(n.enabled ? "ON" : "OFF", systemImage: "clock")
            .font(.caption.bold()).foregroundStyle(.orange).fixedSize()
        } else {
          Text(enabled ? detail(n) : "OFF").monospacedDigit()
            .foregroundStyle(enabled ? Color.mintSignal : Color.gray)
        }
        ActivityLight(s: s, id: n.id, enabled: enabled)
      }.padding(.trailing, 10).frame(height: PatchLayout.header).background(
        Color.white.opacity(0.05))
      HStack(alignment: .top, spacing: 0) {
        column(n, .input, target)
        column(n, .output, target)
      }.frame(height: PatchLayout.body)
        .opacity(enabled || s.wire != nil ? 1 : 0.48)
    }.frame(width: PatchLayout.width, height: PatchLayout.height)
      .background(Color.panel, in: RoundedRectangle(cornerRadius: 10))
      .overlay(RoundedRectangle(cornerRadius: 10).fill(border.opacity(hot ? 0.13 : 0)))
      .overlay(RoundedRectangle(cornerRadius: 10).stroke(border, lineWidth: hot ? 3 : 1.5))
      .shadow(color: border.opacity(hot ? 0.52 : 0), radius: 9)
      .opacity(dim ? 0.45 : 1)
  }

  private func detail(_ n: Node) -> String {
    if n.kind == "Clock" { return "\(Int(s.project.bpm))" }
    if n.kind == "Harmony" { return s.chordName }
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
        let connected = s.connected.contains(jack)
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
