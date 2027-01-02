import Foundation

extension Project {
  package static let ensembleStyle = 7
  package static let styles = [
    "Progressive Trance", "Dubstep", "Ambient", "Minimal Techno",
    "Pocket Garage", "Clave House", "Drifting Glass", "Progressive Trance — Ensemble",
  ]
  package static func demo(_ style: Int) -> Project {
    var p = Project()
    p.name = styles[style]
    for (i, k) in ["Drum", "Drum", "Drum", "Bass", "Arpeggiator", "Pad", "Melody"].enumerated() {
      let y = 30 + Double(i) * 116
      var node = Node(k, 2 + i, 315, y)
      if i < 3 {
        node.values = [
          "Instrument": Double(i), "Rhythm Pattern": Double(i), "Velocity": [117, 96, 79][i],
        ]
      }
      if i == 3 { node.values = ["Rhythm": 1, "Gate": 0.62] }
      if i == 4 { node.values = ["Direction": 2, "Velocity": 82] }
      if i == 5 { node.values = ["Velocity": 65] }
      p.nodes.append(node)
      p.nodes.append(Node("MIDI Output", 10 + i, 610, y, ["Channel": Double(i + 1)]))
      p.edges += [Edge(0, .clock, 2 + i), Edge(2 + i, .notes, 10 + i)]
      if i >= 3 { p.edges.append(Edge(1, i == 4 ? .chord : .harmony, 2 + i)) }
    }
    p.nodes += [Node("LFO", 20, 315, 842), Node("MIDI CC Output", 21, 610, 842, ["Channel": 4])]
    p.edges += [Edge(0, .clock, 20), Edge(20, .modulation, 21)]
    func edit(_ id: Int, _ values: [String: Double]) {
      if let i = p.nodes.firstIndex(where: { $0.id == id }) {
        p.nodes[i].values.merge(values) { _, new in new }
      }
    }
    p.seed += style * 131
    switch style {
    case 1:
      p.bpm = 140
      p.key = 5
      p.mode = 3
      p.swing = 0.16
      p.progression = [Segment(0, 6), Segment(1, 2), Segment(5, 4), Segment(3, 4)]
      edit(2, ["Rhythm Pattern": 4])
      edit(3, ["Rhythm Pattern": 5])
      edit(4, ["Rhythm Pattern": 6, "Probability": 0.71])
      edit(5, ["Rhythm": 3, "Octave": 1, "Syncopation": 0.32])
      edit(6, ["Rate": 1, "Probability": 0.45])
      edit(20, ["Waveform": 1, "Rate": 2, "Depth": 1])
    case 2:
      p.bpm = 72
      p.mode = 2
      p.key = 2
      p.progression = [0, 3, 6, 2].map { Segment($0, 8) }
      p.mix[0].mute = true
      p.mix[1].mute = true
      edit(4, ["Instrument": 3, "Probability": 0.21])
      edit(5, ["Rhythm": 2, "Density": 0.45, "Gate": 1])
      edit(6, ["Rate": 0, "Probability": 0.62, "Gate": 1])
      edit(7, ["Note Duration": 8, "Voicing": 1])
      edit(8, ["Density": 0.35, "Motif Length": 12])
      edit(20, ["Rate": 0.05])
    case 3:
      p.bpm = 125
      p.key = 8
      p.fixed = true
      p.swing = 0.32
      p.nodes.append(
        Node("Euclidean Rhythm", 22, 35, 600, ["Steps": 16, "Hits": 7, "Rotation": 2]))
      p.edges += [Edge(0, .clock, 22), Edge(22, .rhythm, 4)]
      edit(5, ["Rhythm": 3, "Density": 0.8])
      edit(6, ["Octaves": 1, "Probability": 0.47])
      edit(20, ["Waveform": 3, "Rate": 0.25])
      p.mix[5].mute = true
      p.mix[6].mute = true
    case 4:
      p.bpm = 132
      p.key = 2
      p.mode = 2
      p.swing = 0.42
      p.progression = [0, 3, 5, 4].map { Segment($0, 4, quality: .seventh) }
      edit(2, ["Rhythm Pattern": 11, "Variation": 0])
      edit(4, ["Rhythm Pattern": 13, "Velocity": 68])
      edit(5, ["Rhythm": 10, "Line": 3, "Syncopation": 0, "Octave Variation": 0, "Gate": 0.92])
      edit(6, ["Direction": 6, "Rate": 8, "Octaves": 1, "Probability": 0.68, "Velocity": 66])
      edit(7, ["Voicing": 5, "Velocity": 52])
      edit(8, ["Algorithm": 2, "Rate": 2, "Density": 0.48, "Motif Length": 16])
    case 5:
      p.bpm = 119
      p.key = 7
      p.mode = 5
      p.progression = [
        Segment(0, 8, quality: .dominant7), Segment(3, 4, quality: .add9),
        Segment(1, 4, quality: .minor7),
      ]
      edit(3, ["Rhythm Pattern": 8, "Instrument": 3, "Variation": 0])
      edit(4, ["Rhythm Pattern": 14, "Probability": 0.82])
      edit(5, ["Rhythm": 4, "Line": 1, "Syncopation": 0, "Octave Variation": 0])
      edit(6, ["Direction": 4, "Rate": 5, "Probability": 0.7, "Velocity": 72])
      edit(7, ["Voicing": 4, "Note Duration": 2])
      edit(8, ["Algorithm": 1, "Range": 24, "Density": 0.72])
    case 6:
      p.bpm = 84
      p.key = 0
      p.mode = 4
      p.progression = [0, 1, 5, 4].map { Segment($0, 8, quality: .seventh) }
      p.nodes.append(
        Node(
          "Euclidean Rhythm", 22, 35, 600,
          [
            "Algorithm": 3, "Steps": 13, "Hits": 5, "Refresh": 2, "Seed": 57,
          ]))
      p.edges += [Edge(0, .clock, 22), Edge(22, .rhythm, 4)]
      edit(2, ["Rhythm Pattern": 7, "Velocity": 83])
      p.mix[1].mute = true
      edit(4, ["Instrument": 3, "Velocity": 67])
      edit(5, ["Rhythm": 8, "Line": 4, "Syncopation": 0, "Gate": 1])
      edit(6, ["Direction": 8, "Rate": 7, "Velocity": 62, "Gate": 0.94, "Variation": 0])
      edit(7, ["Voicing": 6, "Note Duration": 8, "Velocity": 49])
      edit(8, ["Algorithm": 4, "Motif Length": 12, "Rate": 5, "Density": 0.56, "Range": 25])
      edit(20, ["Rate": 0.05, "Depth": 0.45])
    case ensembleStyle:
      // A regular pulse makes the transition from eighths to offbeats easy to hear.
      edit(2, ["Variation": 0, "Fill Probability": 0])
      edit(5, ["Rhythm": 11, "Syncopation": 0, "Octave Variation": 0])
      edit(6, ["Rate": 2, "Velocity": 76])
      edit(8, ["Rate": 1, "Density": 0.55, "Velocity": 106])
      for i in p.nodes.indices {
        switch p.nodes[i].id {
        case 5: p.nodes[i].interaction = Interaction(source: 2, mode: .avoid)
        case 6: p.nodes[i].interaction = Interaction(source: 8, mode: .complement)
        default: break
        }
      }
    default: break
    }
    return p
  }
}
