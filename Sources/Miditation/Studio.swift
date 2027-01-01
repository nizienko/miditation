import AppKit
import Combine
import MusicEngine
import PatchKit
import SwiftUI

final class Studio: ObservableObject {
  let registry = Registry()
  let midi = MIDI()
  @Published var project = Project.demo(0) {
    didSet {
      dirty = true
      if playing { player.update(project) }
    }
  }
  @Published var live = Telemetry()
  @Published var playing = false
  @Published var names = [Int32: String]()
  @Published var warning = ""
  @Published var selected = 1
  @Published var wire: Cable?
  @Published var pointer: CGPoint?
  @Published var hover: Jack?
  @Published var zoom = 0.76
  @Published var pan = CGSize.zero
  @Published var perform = false
  @Published var file: URL?
  @Published var exportBars = 16
  @Published var dirty = false
  @Published var recent = (UserDefaults.standard.stringArray(forKey: "recent") ?? []).map {
    URL(fileURLWithPath: $0)
  }
  lazy var player = Player(send: { [midi] batch in midi.send(batch) }) {
    [weak self] snapshot, running, reason in
    DispatchQueue.main.async {
      guard let self else { return }
      self.playing = running
      self.live = snapshot
      if let reason { self.warning = reason }
    }
  }
  var node: Node? { project.nodes.first { $0.id == selected } }
  var context: MusicEngine.Context { project.context(live.tick) }
  var missing: Bool {
    names[project.device] == nil || project.nodes.compactMap(\.device).contains { names[$0] == nil }
  }
  func scan() {
    let current = midi.scan()
    if current != names { names = current }
    if missing && playing {
      stop()
      warning = "Disconnected. Reconnect and use Panic before playback."
    }
    if let error = midi.error { warning = error }
  }
  func play() {
    scan()
    guard !missing else {
      warning = "Select an available MIDI destination"
      return
    }
    warning = ""
    playing = true
    player.play(project)
  }
  func stop(_ panic: Bool = false) {
    player.stop(project, panic: panic)
    playing = false
  }
  func load(_ p: Project, url: URL? = nil) {
    stop()
    project = p
    selected = p.nodes.first { $0.kind == "Harmony" }?.id ?? 0
    wire = nil
    file = url
    dirty = false
    live = Telemetry()
    pan = .zero
    zoom = 0.76
    warning = ""
  }
  func add(_ kind: String) {
    guard project.nodes.count < 256 else {
      warning = "Maximum 256 blocks"
      return
    }
    let id = (project.nodes.map(\.id).max() ?? 0) + 1
    let offset = Double(id % 5) * 24
    project.nodes.append(
      Node(kind, id, (180 - pan.width + offset) / zoom, (130 - pan.height + offset) / zoom))
    selected = id
  }
  func remove() {
    guard let n = node, registry.category(n.kind) != .source else { return }
    var p = project
    p.edges.removeAll { $0.from == selected || $0.to == selected }
    p.nodes.removeAll { $0.id == selected }
    wire = nil
    project = p
    selected = p.nodes[0].id
  }
  var layout: PatchLayout {
    PatchLayout(project, registry, zoom: zoom, pan: pan, selected: selected)
  }

  func cancelCable() {
    wire = nil
    pointer = nil
    hover = nil
  }

  func connect(_ cable: Cable, _ jack: Jack) {
    defer { cancelCable() }
    do {
      let updated = try cable.connect(jack, in: project, registry)
      if updated.edges != project.edges { project = updated }
      selected = jack.node
    } catch { warning = error.localizedDescription }
  }

  func disconnect(_ edge: MusicEngine.Edge) {
    cancelCable()
    project.edges.removeAll { $0 == edge }
  }

  func blockTitle(_ id: Int) -> String {
    guard let n = project.nodes.first(where: { $0.id == id }) else { return "#\(id)" }
    let suffix =
      registry.category(n.kind) == .output ? " · Ch \(Int(n.values["Channel"] ?? 1))" : ""
    return "\(n.kind) #\(id)" + suffix
  }

  func move(_ id: Int, _ delta: CGSize) {
    guard let n = project.nodes.first(where: { $0.id == id }) else { return }
    var p = project
    for i in p.nodes.indices
    where p.nodes[i].id == id || (n.group != 0 && p.nodes[i].group == n.group) {
      p.nodes[i].x += delta.width / zoom
      p.nodes[i].y += delta.height / zoom
    }
    project = p
  }
}
extension Color {
  static let mintSignal = Color(red: 0.36, green: 0.93, blue: 0.78)
  static let panel = Color(red: 0.103, green: 0.114, blue: 0.146)
  static let desk = Color(red: 0.059, green: 0.067, blue: 0.091)
}
func tintFor(_ p: MusicEngine.Port) -> Color {
  switch p {
  case .clock: return .orange
  case .harmony, .chord: return .purple
  case .notes: return .mintSignal
  case .modulation: return .pink
  case .rhythm: return .cyan
  case .midi: return .blue
  }
}
