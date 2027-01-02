import MusicEngine
import SwiftUI

struct Inspector: View {
  @Bindable var s: Studio
  var body: some View {
    ScrollView {
      if let n = s.node {
        // SwiftUI can read an outgoing binding after a shorter patch has replaced its arrays.
        let node = Binding<Node>(
          get: { s.project.nodes.first { $0.id == n.id } ?? n },
          set: { updated in
            if let i = s.project.nodes.firstIndex(where: { $0.id == n.id }) {
              s.project.nodes[i] = updated
            }
          })
        VStack(alignment: .leading, spacing: 14) {
          Text("INSPECTOR   /   #\(n.id)").font(.caption).foregroundStyle(.secondary)
          HStack {
            Text(n.kind).font(.title2.bold())
            Spacer()
            Toggle("Enabled", isOn: node.enabled)
              .toggleStyle(.switch).labelsHidden().accessibilityLabel("Enabled")
          }
          if s.isEnabled(n) != n.enabled {
            Label(n.enabled ? "On next bar" : "Off next bar", systemImage: "clock")
              .foregroundStyle(.orange).font(.callout)
          }
          if n.kind == "Clock" { clock }
          if n.kind == "Harmony" { harmony }
          if s.registry.category(n.kind) == .output {
            Picker("Destination", selection: node.device) {
              Text("Main").tag(Int32?.none)
              ForEach(s.names.keys.sorted(), id: \.self) { d in
                Text(s.names[d] ?? "").tag(Optional(d))
              }
            }
          }
          ScopeView(s: s, n: n)
          if s.registry.isVoice(n.kind) {
            InteractionControl(
              rule: node.interaction,
              sources: s.project.nodes.filter { $0.id != n.id && s.registry.isVoice($0.kind) })
          }
          let params = s.registry.params(n.kind)
          ForEach(params, id: \.name) { p in
            ParameterControl(
              s: s, id: n.id, p: p, label: label(p, n.kind),
              current: n.values[p.name] ?? p.initial, link: n.links[p.name])
          }
          if n.kind == "Euclidean Rhythm" {
            Text("Refresh reshuffles Scatter and Metric after the selected number of cycles.")
              .font(.caption).foregroundStyle(.secondary)
          }
          if s.registry.inputs(n.kind).contains(.modulation) {
            Picker("LFO target", selection: node.target) {
              Text("None").tag("")
              ForEach(params, id: \.name) { Text(label($0, n.kind)).tag($0.name) }
            }
          }
          Divider()
          Stepper("Move group  ·  \(n.group)", value: node.group, in: 0...16)
          Text("Group 0 moves independently.").font(.caption).foregroundStyle(.secondary)
          Text("ROUTING").font(.caption)
          ForEach(s.project.edges.filter { $0.to == n.id || $0.from == n.id }, id: \.self) { e in
            HStack {
              Text("#\(e.from)  →  #\(e.to)  ·  " + e.port.rawValue).foregroundStyle(
                tintFor(e.port))
              Spacer()
              Button("×") { s.disconnect(e) }.help("Disconnect")
            }
          }
          NodeStats(s: s, id: n.id)
          if s.registry.category(n.kind) != .source {
            Button("Delete block", role: .destructive) { s.remove() }
          }
        }.padding(16)
      }
    }
  }
  private func label(_ p: Parameter, _ kind: String) -> String {
    if p.name == "Octave" { return "Start Octave" }
    if p.name == "Octaves" && kind == "Pad" { return "Octave Shift" }
    return p.name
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
      if !s.project.fixed {
        HStack {
          Text("\(s.project.progression.count) chords").foregroundStyle(.secondary)
          Spacer()
          Button("+1") { s.project.progression.append(Segment(0, s.project.beats)) }
            .help("Append a chord").disabled(s.project.progression.count >= 256)
          Button("+4") { s.project.appendFourChords() }
            .help("Append four chords in this scale").disabled(s.project.progression.count > 252)
        }
      }
      let scale = s.project.scale
      let current = s.chordIndex
      LazyVStack(spacing: 10) {
        ForEach(0..<(s.project.fixed ? 1 : s.project.progression.count), id: \.self) { i in
          if s.project.progression.indices.contains(i) {
            segment(i, scale: scale, active: i == current)
          }
        }
      }
    }
  }
  func segment(_ i: Int, scale: [Int], active: Bool) -> some View {
    let step = s.project.progression[i]
    let segment = Binding<Segment>(
      get: { s.project.progression.indices.contains(i) ? s.project.progression[i] : step },
      set: { updated in
        if s.project.progression.indices.contains(i) { s.project.progression[i] = updated }
      })
    let chord = step.quality.chord(scale, degree: step.degree)
    let outside = chord.pitches.contains { pitch in !scale.contains { $0 % 12 == pitch % 12 } }
    return VStack(spacing: 6) {
      HStack {
        Text("\(i + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        Text(chord.name).bold().foregroundStyle(active ? Color.mintSignal : .primary)
        Spacer()
        Text(chord.pitches.map { keys[$0 % 12] }.joined(separator: " · "))
          .font(.caption).foregroundStyle(outside ? Color.orange : .secondary)
      }
      HStack {
        Picker("Root", selection: segment.degree) {
          ForEach(0..<7, id: \.self) { d in Text(keys[scale[d] % 12]).tag(d) }
        }.frame(width: 62)
        Picker("Chord", selection: segment.quality) {
          ForEach(ChordQuality.allCases, id: \.self) { quality in
            let name = quality.chord(scale, degree: step.degree).name
            Text(quality == .triad || quality == .seventh ? "Auto · " + name : name)
              .tag(quality)
          }
        }
      }.labelsHidden()
      if outside {
        Text("Contains notes outside the scale").font(.caption).foregroundStyle(.orange)
      }
      if !s.project.fixed {
        Stepper(
          "\(step.beats) beats", value: segment.beats,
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
      Color.mintSignal.opacity(active ? 0.14 : 0.03),
      in: RoundedRectangle(cornerRadius: 8))
  }
}

private struct InteractionControl: View {
  @Binding var rule: Interaction?
  let sources: [Node]

  private func label(_ node: Node) -> String {
    let kind = node.kind == "Drum" && (node.values["Instrument"] ?? 0) == 0 ? "Kick" : node.kind
    return "\(kind) #\(node.id)"
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("CONDUCTOR").font(.caption).foregroundStyle(.secondary)
      Picker(
        "Listen to",
        selection: Binding<Int?>(
          get: { rule?.source },
          set: { id in
            rule = id.map {
              Interaction(source: $0, mode: rule?.mode ?? .avoid, amount: rule?.amount ?? 1)
            }
          })
      ) {
        Text("None").tag(Int?.none)
        ForEach(sources) { source in Text(label(source)).tag(Optional(source.id)) }
      }
      if let current = rule {
        Picker(
          "Interaction",
          selection: Binding(
            get: { rule?.mode ?? current.mode }, set: { rule?.mode = $0 })
        ) {
          ForEach(Interaction.Mode.allCases, id: \.self) { mode in Text(mode.rawValue).tag(mode) }
        }.pickerStyle(.segmented).labelsHidden()
        HStack {
          Text("Amount")
          Spacer()
          Text(current.amount, format: .percent.precision(.fractionLength(0)))
            .monospacedDigit().foregroundStyle(Color.mintSignal)
        }
        Slider(
          value: Binding(get: { rule?.amount ?? current.amount }, set: { rule?.amount = $0 }),
          in: 0...1, step: 0.01
        ).accessibilityLabel("Interaction amount")
        Text(
          current.mode == .avoid
            ? "Skip shared attacks. Perform → Cohesion sets the overall strength."
            : "Leave half a beat after each attack, then accent the reply. Adjust Cohesion in Perform."
        ).font(.caption).foregroundStyle(.secondary)
      }
    }
    Divider()
  }
}

private struct NodeStats: View {
  let s: Studio
  let id: Int
  var body: some View {
    Text("Last tick   \(s.live.activity[id] ?? 0)    •    MIDI   \(s.live.counts[id] ?? 0)")
      .font(.caption.monospaced())
  }
}

private struct ParameterControl: View {
  let s: Studio
  let id: Int
  let p: Parameter
  let label: String
  let current: Double
  let link: String?

  var body: some View {
    let value = Binding<Double>(
      get: { current },
      set: { v in
        if let i = s.project.nodes.firstIndex(where: { $0.id == id }) {
          s.project.nodes[i].values[p.name] = v
        }
      })
    return VStack(spacing: 4) {
      HStack {
        Text(label)
        Spacer()
        if p.name == "Octave" {
          Text("C\(Int(value.wrappedValue))").monospacedDigit().foregroundStyle(Color.mintSignal)
        } else if p.choices.isEmpty {
          Text(value.wrappedValue, format: .number.precision(.fractionLength(p.step == 1 ? 0 : 2)))
            .monospacedDigit().foregroundStyle(Color.mintSignal)
        }
        if p.linkable {
          Menu(link ?? "Link") {
            ForEach(["None"] + macros, id: \.self) { m in
              Button(m) {
                if let i = s.project.nodes.firstIndex(where: { $0.id == id }) {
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
}
