import MusicEngine
import SwiftUI

struct Perform: View {
  let s: Studio
  var body: some View {
    VStack(spacing: 16) {
      LivePads(s: s)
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
        Divider().frame(height: 32)
        VStack(alignment: .leading) {
          HStack {
            Text("COHESION").font(.caption.bold())
            Spacer()
            Text(s.cohesion, format: .percent.precision(.fractionLength(0)))
              .font(.caption.monospacedDigit())
          }.foregroundStyle(Color.mintSignal)
          Slider(
            value: Binding(get: { s.cohesion }, set: { s.cohesion = ($0 * 100).rounded() / 100 }),
            in: 0...1
          ).accessibilityLabel("Cohesion")
        }
        .help("0% bypasses Conductor. Raise to apply Avoid and Complement, and share leads in live sections.")
      }
      ScrollView {
        ForEach(0..<16, id: \.self) { i in
          MixerRow(
            s: s, channel: i, name: parts(i), strip: s.project.mix[i], audible: s.project.audible(i)
          )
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

private struct MixerRow: View {
  let s: Studio
  let channel: Int
  let name: String
  let strip: Strip
  let audible: Bool

  private func binding<Value>(_ key: WritableKeyPath<Strip, Value>) -> Binding<Value> {
    Binding(
      get: { strip[keyPath: key] },
      set: { s.project.mix[channel][keyPath: key] = $0 })
  }

  var body: some View {
    HStack(spacing: 14) {
      Text(String(format: "%02d", channel + 1)).monospacedDigit().foregroundStyle(Color.mintSignal)
      Text(name).lineLimit(1).frame(width: 145, alignment: .leading)
      ChannelPattern(s: s, channel: channel)
      Toggle("Mute", isOn: binding(\.mute)).toggleStyle(.button).tint(.orange)
      Toggle("Solo", isOn: binding(\.solo)).toggleStyle(.button)
      Slider(value: binding(\.volume), in: 0...1).frame(width: 128).help(
        "Velocity gain")
    }.padding(.horizontal, 12).frame(height: 38).background(
      Color.panel, in: RoundedRectangle(cornerRadius: 7)
    ).opacity(audible ? 1 : 0.62)
  }
}

private struct ChannelPattern: View {
  let s: Studio
  let channel: Int
  var body: some View {
    Pattern(values: s.pattern[channel], current: s.playing ? s.step % 16 : -1)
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
  let s: Studio
  let n: Node
  func value(_ key: String) -> Double {
    n.values[key] ?? s.registry.params(n.kind).first { $0.name == key }?.initial ?? 0
  }
  var body: some View {
    if n.kind == "Euclidean Rhythm" {
      let step = s.playing ? s.step : 0
      let source = s.project.edges.first { $0.to == n.id && $0.port == .modulation }
      let level = source.flatMap { s.playing ? s.live.levels[$0.from] : nil }
      let grid = s.registry.rhythmPreview(n, project: s.project, step: step, modulation: level)
      let highlight = s.playing ? step % grid.count : -1
      let count = grid.count
      Canvas { ctx, size in
        for i in 0..<count {
          let angle = 2 * Double.pi * Double(i) / Double(count)
          let center = CGPoint(x: size.width / 2 + 68 * sin(angle), y: 80 - 68 * cos(angle))
          let hit = grid[i]
          let r = min(6, 185 / Double(count))
          let dot = Path(
            ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r))
          let color: Color =
            highlight == i ? .orange : (hit ? .mintSignal : .gray.opacity(0.3))
          ctx.fill(dot, with: .color(color))
        }
      }.frame(height: 160)
    } else if !s.playing && (n.kind == "Drum" || n.kind == "Bass") {
      let source = s.project.edges.first { $0.to == n.id && $0.port == .rhythm }
      if let source {
        Text("Rhythm from #\(source.from) overrides pattern").font(.caption).foregroundStyle(.secondary)
      } else {
        let grid = s.registry.rhythmPreview(n, project: s.project, step: 0)
        Pattern(values: grid.map { $0 ? 100 : 0 }, current: -1)
          .help("Base pattern before fills, variation and probability")
      }
    } else if n.kind == "LFO" {
      let shape = Int(value("Waveform"))
      let offset = value("Offset")
      let depth = value("Depth")
      Canvas { ctx, size in
        var path = Path()
        for i in 0...128 {
          let x = Double(i) / 128
          let y = waveform(
            shape, phase: x * 2, random: Double((i / 16) * 37 % 13) / 13)
          let v = min(1, max(0, offset + depth * y / 2))
          let point = CGPoint(x: x * size.width, y: (1 - v) * size.height)
          if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        ctx.stroke(path, with: .color(.pink), lineWidth: 2)
      }.frame(height: 64)
      ProgressView(value: s.live.levels[n.id] ?? 0)
    } else if let ch = channel {
      Pattern(values: s.pattern[ch], current: s.step % 16)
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
