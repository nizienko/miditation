import MusicEngine
import SwiftUI

struct Patch: View {
  @ObservedObject var s: Studio
  @State private var previous = CGSize.zero
  @State private var dragged = CGSize.zero
  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .topLeading) {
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
          for e in s.project.edges {
            guard let a = s.project.nodes.first(where: { $0.id == e.from }),
              let b = s.project.nodes.first(where: { $0.id == e.to })
            else { continue }
            let u = s.registry.outputs(a.kind).firstIndex(of: e.port) ?? 0
            let v = s.registry.inputs(b.kind).firstIndex(of: e.port) ?? 0
            let start = point(a, 198, u)
            let end = point(b, 0, v)
            let d = max(38, abs(end.x - start.x) * 0.46)
            var path = Path()
            path.move(to: start)
            path.addCurve(
              to: end, control1: CGPoint(x: start.x + d, y: start.y),
              control2: CGPoint(x: end.x - d, y: end.y))
            let active = s.playing && s.live.tick - (s.live.activity[a.id] ?? -100) < 14
            ctx.stroke(
              path, with: .color(tintFor(e.port).opacity(active ? 1 : 0.48)),
              lineWidth: active ? 2.8 : 1.6)
          }
        }.contentShape(Rectangle()).onTapGesture { s.wire = nil }
          .gesture(
            DragGesture().onChanged { v in
              s.pan.width += v.translation.width - previous.width
              s.pan.height += v.translation.height - previous.height
              previous = v.translation
            }.onEnded { _ in previous = .zero })
        ForEach(s.project.nodes) { n in
          card(n).scaleEffect(s.zoom, anchor: .topLeading)
            .offset(x: n.x * s.zoom + s.pan.width, y: n.y * s.zoom + s.pan.height)
            .zIndex(s.selected == n.id ? 2 : 1)
        }
      }.frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading).background(
        Color.desk
      ).clipped()
        .overlay(alignment: .bottomLeading) {
          HStack {
            Button("Fit") {
              let width = (s.project.nodes.map(\.x).max() ?? 0) + 240
              let height = (s.project.nodes.map(\.y).max() ?? 0) + 140
              s.zoom = max(0.25, min(1, min(geo.size.width / width, geo.size.height / height)))
              s.pan = .zero
            }
            Slider(value: $s.zoom, in: 0.25...1.6).frame(width: 90)
            Text("\(Int(s.zoom*100))%").monospacedDigit()
            if let w = s.wire { Button("Cancel · " + w.port.rawValue) { s.wire = nil } }
          }.padding(9).background(.regularMaterial, in: Capsule()).padding()
        }
    }
  }
  func point(_ n: Node, _ x: Double, _ row: Int) -> CGPoint {
    CGPoint(
      x: (n.x + x) * s.zoom + s.pan.width, y: (n.y + 41 + Double(row) * 17) * s.zoom + s.pan.height)
  }
  func card(_ n: Node) -> some View {
    let input = s.registry.inputs(n.kind)
    let output = s.registry.outputs(n.kind)
    let active = s.playing && s.live.tick - (s.live.activity[n.id] ?? -100) < 16
    return VStack(spacing: 0) {
      HStack(spacing: 6) {
        Circle().fill(active ? Color.mintSignal : Color.gray).frame(width: 7, height: 7)
        Text(n.kind).bold()
        Spacer()
        Text(detail(n)).foregroundStyle(Color.mintSignal).monospacedDigit()
      }.padding(.horizontal, 10).frame(height: 32).background(Color.white.opacity(0.04))
        .contentShape(Rectangle())
        .gesture(
          DragGesture(minimumDistance: 0, coordinateSpace: .global).onChanged { v in
            s.selected = n.id
            let delta = CGSize(
              width: v.translation.width - dragged.width,
              height: v.translation.height - dragged.height)
            if delta != .zero { s.move(n.id, delta) }
            dragged = v.translation
          }.onEnded { _ in dragged = .zero })
      HStack(alignment: .top, spacing: 0) {
        column(n, input, false)
        Spacer()
        column(n, output, true)
      }
      Spacer(minLength: 0)
    }.frame(width: 198, height: 106).background(Color.panel, in: RoundedRectangle(cornerRadius: 10))
      .overlay(
        RoundedRectangle(cornerRadius: 10).stroke(
          s.selected == n.id ? Color.mintSignal : Color.white.opacity(0.16), lineWidth: 1.5)
      )
      .onTapGesture { s.selected = n.id }
  }
  func detail(_ n: Node) -> String {
    if n.kind == "Clock" { return "\(Int(s.project.bpm))" }
    if n.kind == "Harmony" { return s.context.name }
    if s.registry.category(n.kind) == .output { return "CH \(Int(n.values["Channel"] ?? 1))" }
    if n.kind == "Drum" {
      return ["Kick", "Clap", "Hat", "Perc"][Int(n.values["Instrument"] ?? 0)]
    }
    return n.group == 0 ? "#\(n.id)" : "G\(n.group)"
  }
  func column(_ n: Node, _ ports: [MusicEngine.Port], _ output: Bool) -> some View {
    VStack(alignment: output ? .trailing : .leading, spacing: 0) {
      ForEach(ports, id: \.self) { port in
        Button {
          s.selected = n.id
          if output { s.wire = MusicEngine.Edge(n.id, port, n.id) } else { s.input(port, n.id) }
        } label: {
          HStack(spacing: 5) {
            if output { Text(port.rawValue) }
            Circle().fill(tintFor(port)).frame(width: 9, height: 9)
            if !output { Text(port.rawValue) }
          }.frame(height: 17)
        }.buttonStyle(.plain).font(.system(size: 11, weight: .medium, design: .monospaced))
          .disabled(output && port == .midi)
          .help(output ? "Start cable" : "Connect selected output or unplug input")
      }
    }
  }
}
