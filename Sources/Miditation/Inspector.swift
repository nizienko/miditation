import MusicEngine
import SwiftUI

struct Inspector: View {
  @ObservedObject var s: Studio
  var body: some View {
    ScrollView {
      if let n = s.node, let i = s.project.nodes.firstIndex(where: { $0.id == n.id }) {
        VStack(alignment: .leading, spacing: 14) {
          Text("INSPECTOR   /   #\(n.id)").font(.caption).foregroundStyle(.secondary)
          Text(n.kind).font(.title2.bold())
          if n.kind == "Clock" { clock }
          if n.kind == "Harmony" { harmony }
          if s.registry.category(n.kind) == .output {
            Picker("Destination", selection: $s.project.nodes[i].device) {
              Text("Main").tag(Int32?.none)
              ForEach(s.names.keys.sorted(), id: \.self) { d in
                Text(s.names[d] ?? "").tag(Optional(d))
              }
            }
          }
          ScopeView(s: s, n: n)
          let params = s.registry.params(n.kind)
          ForEach(params, id: \.name) { p in control(n, p) }
          if s.registry.inputs(n.kind).contains(.modulation) {
            Picker("LFO target", selection: $s.project.nodes[i].target) {
              Text("None").tag("")
              ForEach(params, id: \.name) { Text($0.name).tag($0.name) }
            }
          }
          Divider()
          Stepper("Move group  ·  \(n.group)", value: $s.project.nodes[i].group, in: 0...16)
          Text("Group 0 moves independently.").font(.caption).foregroundStyle(.secondary)
          Text("ROUTING").font(.caption)
          ForEach(s.project.edges.filter { $0.to == n.id || $0.from == n.id }, id: \.self) { e in
            HStack {
              Text("#\(e.from)  →  #\(e.to)  ·  " + e.port.rawValue).foregroundStyle(
                tintFor(e.port))
              Spacer()
              Button("×") { s.project.edges.removeAll { $0 == e } }
            }
          }
          Text(
            "Last tick   \(s.live.activity[n.id] ?? 0)    •    MIDI   \(s.live.counts[n.id] ?? 0)"
          ).font(.caption.monospaced())
          if s.registry.category(n.kind) != .source {
            Button("Delete block", role: .destructive) { s.remove() }
          }
        }.padding(16)
      }
    }
  }
  func control(_ n: Node, _ p: Parameter) -> some View {
    let value = Binding<Double>(
      get: { n.values[p.name] ?? p.initial },
      set: { v in
        if let i = s.project.nodes.firstIndex(where: { $0.id == n.id }) {
          s.project.nodes[i].values[p.name] = v
        }
      })
    return VStack(spacing: 4) {
      HStack {
        Text(p.name)
        Spacer()
        if p.choices.isEmpty {
          Text(value.wrappedValue, format: .number.precision(.fractionLength(p.step == 1 ? 0 : 2)))
            .monospacedDigit().foregroundStyle(Color.mintSignal)
        }
        if p.linkable {
          Menu(n.links[p.name] ?? "Link") {
            ForEach(["None"] + macros, id: \.self) { m in
              Button(m) {
                if let i = s.project.nodes.firstIndex(where: { $0.id == n.id }) {
                  s.project.nodes[i].links[p.name] = m == "None" ? nil : m
                }
              }
            }
          }.fixedSize().controlSize(.small)
        }
      }
      if p.choices.isEmpty {
        Slider(value: value, in: p.range, step: p.step)
      } else {
        Picker(p.name, selection: value) {
          ForEach(p.choices.indices, id: \.self) { i in Text(p.choices[i]).tag(Double(i)) }
        }.labelsHidden()
      }
      if p.name == "CC Number" {
        Text(Electribe.controls[Int(value.wrappedValue)] ?? "Custom CC").font(.caption)
      }
    }
  }
  var clock: some View {
    Group {
      Stepper("Beats   \(s.project.beats)", value: $s.project.beats, in: 1...16)
      Picker("Unit", selection: $s.project.unit) {
        ForEach([2, 4, 8, 16], id: \.self) { i in Text("1/\(i)").tag(i) }
      }
      Slider(value: $s.project.swing, in: 0...1) { Text("Swing") }
      Toggle("Send Clock / Start / Stop", isOn: $s.project.sync)
      TextField("Project seed", value: $s.project.seed, format: .number)
    }
  }
  var harmony: some View {
    VStack(alignment: .leading, spacing: 10) {
      Picker("Key", selection: $s.project.key) {
        ForEach(keys.indices, id: \.self) { i in Text(keys[i]).tag(i) }
      }
      Picker("Scale", selection: $s.project.mode) {
        ForEach(scales.indices, id: \.self) { i in Text(scales[i]).tag(i) }
      }
      Picker("Mode", selection: $s.project.fixed) {
        Text("Static chord").tag(true)
        Text("Progression").tag(false)
      }.pickerStyle(.segmented).labelsHidden()
      ForEach(Array(s.project.progression.indices.prefix(s.project.fixed ? 1 : 256)), id: \.self) {
        i in
        segment(i)
      }
      if !s.project.fixed {
        Button("+ Add chord") { s.project.progression.append(Segment(0, s.project.beats)) }
          .disabled(s.project.progression.count >= 256)
      }
    }
  }
  func segment(_ i: Int) -> some View {
    VStack {
      Picker("Chord \(i+1)", selection: $s.project.progression[i].degree) {
        ForEach(0..<7, id: \.self) { d in Text(chord(d)).tag(d) }
      }
      if !s.project.fixed {
        Stepper(
          "\(s.project.progression[i].beats) beats", value: $s.project.progression[i].beats,
          in: 1...64)
        HStack {
          Button("↑") { s.project.progression.swapAt(i, i - 1) }.disabled(i == 0)
          Button("↓") { s.project.progression.swapAt(i, i + 1) }.disabled(
            i + 1 == s.project.progression.count)
          Button("Remove") { s.project.progression.remove(at: i) }.disabled(
            s.project.progression.count == 1)
        }
      }
    }.padding(10).background(
      Color.mintSignal.opacity(s.context.index == i ? 0.14 : 0.03),
      in: RoundedRectangle(cornerRadius: 8))
  }
  func chord(_ d: Int) -> String {
    var p = s.project
    p.progression = [Segment(d)]
    return p.context(0).name
  }
}
