import MusicEngine
import SwiftUI

struct Perform: View {
  @ObservedObject var s: Studio
  var body: some View {
    VStack(spacing: 16) {
      HStack(spacing: 22) {
        ForEach(macros, id: \.self) { key in
          VStack(alignment: .leading) {
            Text(key.uppercased()).font(.caption.bold())
            Slider(
              value: Binding(
                get: { s.project.global[key] ?? 0.5 }, set: { s.project.global[key] = $0 }),
              in: 0...1)
          }
        }
      }
      ScrollView {
        ForEach(0..<16, id: \.self) { i in
          HStack(spacing: 14) {
            Text(String(format: "%02d", i + 1)).monospacedDigit().foregroundStyle(Color.mintSignal)
            Text(parts(i)).lineLimit(1).frame(width: 145, alignment: .leading)
            Pattern(values: s.live.pattern[i], current: s.playing ? s.live.tick / 24 % 16 : -1)
            Toggle("Mute", isOn: $s.project.mix[i].mute).toggleStyle(.button).tint(.orange)
            Toggle("Solo", isOn: $s.project.mix[i].solo).toggleStyle(.button)
            Slider(value: $s.project.mix[i].volume, in: 0...1).frame(width: 128).help(
              "Velocity gain")
          }.padding(.horizontal, 12).frame(height: 38).background(
            Color.panel, in: RoundedRectangle(cornerRadius: 7)
          ).opacity(s.project.audible(i) ? 1 : 0.62)
        }
      }
    }.padding(20).background(Color.desk)
  }
  func parts(_ channel: Int) -> String {
    let nodes = s.project.nodes
    let names = nodes.filter {
      $0.kind == "MIDI Output" && Int($0.values["Channel"] ?? 1) == channel + 1
    }.compactMap { output -> String? in
      guard let cable = s.project.edges.first(where: { $0.to == output.id }),
        let n = nodes.first(where: { $0.id == cable.from })
      else { return nil }
      if n.kind == "Drum" {
        return ["Kick", "Clap", "Hi-hat", "Percussion"][Int(n.values["Instrument"] ?? 0)]
      }
      return n.kind
    }
    return names.isEmpty ? "—" : names.joined(separator: " + ")
  }
}
struct Pattern: View {
  let values: [Int], current: Int
  var body: some View {
    Canvas { ctx, size in
      let w = size.width / 16
      for i in 0..<16 {
        let h = 3 + CGFloat(values[i]) / 127 * (size.height - 4)
        let rect = CGRect(x: CGFloat(i) * w, y: size.height - h, width: max(1, w - 3), height: h)
        let color: Color =
          i == current ? .orange : (values[i] == 0 ? .gray.opacity(0.35) : .mintSignal)
        ctx.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(color))
      }
    }.frame(height: 24)
  }
}
struct ScopeView: View {
  @ObservedObject var s: Studio
  let n: Node
  func value(_ key: String) -> Double {
    n.values[key] ?? s.registry.params(n.kind).first { $0.name == key }?.initial ?? 0
  }
  var body: some View {
    if n.kind == "Euclidean Rhythm" {
      Canvas { ctx, size in
        let count = Int(value("Steps"))
        for i in 0..<count {
          let angle = 2 * Double.pi * Double(i) / Double(count)
          let center = CGPoint(x: size.width / 2 + 68 * sin(angle), y: 80 - 68 * cos(angle))
          let hit = euclidean(i, count, Int(value("Hits")), Int(value("Rotation")))
          let r = min(6, 185 / Double(count))
          let dot = Path(
            ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r))
          let color: Color =
            s.live.tick / 24 % count == i ? .orange : (hit ? .mintSignal : .gray.opacity(0.3))
          ctx.fill(dot, with: .color(color))
        }
      }.frame(height: 160)
    } else if n.kind == "LFO" {
      Canvas { ctx, size in
        var path = Path()
        for i in 0...128 {
          let x = Double(i) / 128
          let y = waveform(
            Int(value("Waveform")), phase: x * 2, random: Double((i / 16) * 37 % 13) / 13)
          let v = min(1, max(0, value("Offset") + value("Depth") * y / 2))
          let point = CGPoint(x: x * size.width, y: (1 - v) * size.height)
          if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        ctx.stroke(path, with: .color(.pink), lineWidth: 2)
      }.frame(height: 64)
      ProgressView(value: s.live.levels[n.id] ?? 0)
    } else if let ch = channel {
      Pattern(values: s.live.pattern[ch], current: s.live.tick / 24 % 16)
    }
  }
  var channel: Int? {
    let out =
      n.kind == "MIDI Output"
      ? n
      : s.project.nodes.first { a in
        a.kind == "MIDI Output" && s.project.edges.contains(MusicEngine.Edge(n.id, .notes, a.id))
      }
    guard let out else { return nil }
    return Int(out.values["Channel"] ?? 1) - 1
  }
}
