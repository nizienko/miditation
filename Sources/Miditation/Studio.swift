import AppKit
import MusicEngine
import Observation
import PatchKit
import SwiftUI

@Observable final class Studio {
  let registry = Registry()
  let midi = MIDI()
  init() {
    updateChord()
    updateConnections()
  }

  var project = Project.demo(0) {
    didSet {
      cachedLayout = nil
      if project.edges != oldValue.edges { updateConnections() }
      if !dirty { dirty = true }
      if adjustingCohesion {
        if playing { player.setCohesion(project.cohesion) }
      } else if !movingBlocks {
        updateChord()
        if playing { player.update(project) }
      }
    }
  }
  private(set) var connected = Set<Jack>()
  private func updateConnections() {
    connected = Set(
      project.edges.flatMap { edge in
        [Jack(edge.from, edge.port, .output), Jack(edge.to, edge.port, .input)]
      })
  }

  // Only the transport and meters need every report. Keep slower displays independent.
  var live = Telemetry() {
    didSet {
      if live.disabledNodes != disabledNodes { disabledNodes = live.disabledNodes }
      if live.pattern != pattern { pattern = live.pattern }
      if live.tick / 24 != step {
        step = live.tick / 24
        updateChord()
      }
    }
  }
  private(set) var step = 0
  private(set) var pattern = Telemetry().pattern
  private var disabledNodes = Set<Int>()
  private(set) var chordIndex = 0
  private(set) var chordName = ""
  private func updateChord() {
    // The shortest meter beat is a sixteenth, so chords always start on this grid.
    let chord = project.context(step * 24)
    if chordIndex != chord.index { chordIndex = chord.index }
    if chordName != chord.name { chordName = chord.name }
  }
  var playing = false
  var names = [Int32: String]()
  var warning = ""
  var selected = 1 { didSet { cachedLayout = nil } }
  var wire: Cable?
  var pointer: CGPoint?
  var hover: Jack?
  var zoom = 0.76 { didSet { cachedLayout = nil } }
  var pan = CGSize.zero { didSet { cachedLayout = nil } }
  var dragOffset = CGSize.zero { didSet { cachedLayout = nil } }
  @ObservationIgnored private var cachedLayout: PatchLayout?
  @ObservationIgnored private var movingBlocks = false
  @ObservationIgnored private var adjustingCohesion = false
  var cohesion: Double {
    get { project.cohesion }
    set {
      adjustingCohesion = true
      defer { adjustingCohesion = false }
      project.cohesion = newValue
    }
  }
  var perform = false
  var sectionBars = 4
  private var prepared = Performance()
  var performance: Performance { playing ? live.performance : prepared }

  func editQueue(_ edit: QueueEdit) {
    if playing {
      player.editQueue(edit)
    } else {
      prepared.edit(edit)
    }
  }

  var file: URL?
  var exportBars = 16
  var dirty = false
  var recent = (UserDefaults.standard.stringArray(forKey: "recent") ?? []).map {
    URL(fileURLWithPath: $0)
  }
  @ObservationIgnored lazy var player = Player(send: { [midi] batch in midi.send(batch) }) {
    [weak self] snapshot, running, reason in
    DispatchQueue.main.async {
      guard let self else { return }
      if self.playing != running { self.playing = running }
      self.live = snapshot
      if let reason { self.warning = reason }
    }
  }
  var node: Node? { project.nodes.first { $0.id == selected } }
  func isEnabled(_ node: Node) -> Bool {
    playing ? !disabledNodes.contains(node.id) : node.enabled
  }
  func toggleNode(_ id: Int) {
    guard let i = project.nodes.firstIndex(where: { $0.id == id }) else { return }
    project.nodes[i].enabled.toggle()
  }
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
    live = Telemetry()
    live.disabledNodes = project.disabledNodes
    live.performance = prepared
    playing = true
    player.play(project, prepared: prepared)
    prepared = Performance()
  }
  func stop(_ panic: Bool = false) {
    prepared = Performance()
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
    dragOffset = .zero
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
    for i in p.nodes.indices where p.nodes[i].interaction?.source == selected {
      p.nodes[i].interaction = nil
    }
    wire = nil
    project = p
    selected = p.nodes[0].id
  }
  var layout: PatchLayout {
    // Read the dependencies even on a cache hit so SwiftUI keeps tracking them.
    let p = project
    let scale = zoom
    let origin = pan
    let id = selected
    let offset = dragOffset
    if let cachedLayout { return cachedLayout }
    let layout = PatchLayout(
      p, registry, zoom: scale, pan: origin, selected: id, dragOffset: offset)
    cachedLayout = layout
    return layout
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

  func finishMove(_ id: Int) {
    defer { dragOffset = .zero }
    guard dragOffset != .zero, let n = node, n.id == id else { return }
    var p = project
    for i in p.nodes.indices
    where p.nodes[i].id == id || (n.group != 0 && p.nodes[i].group == n.group) {
      p.nodes[i].x += dragOffset.width / zoom
      p.nodes[i].y += dragOffset.height / zoom
    }
    movingBlocks = true
    project = p
    movingBlocks = false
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
