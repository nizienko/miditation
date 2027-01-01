import Foundation

extension Project {
  package static let styles = ["Progressive Trance"]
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
    return p
  }
}
