import Foundation

extension Registry {
  func compile(_ p: Project) throws -> [Node] {
    guard p.version == 1, (30...300).contains(p.bpm), (1...16).contains(p.beats),
      [2, 4, 8, 16].contains(p.unit), (0...1).contains(p.swing),
      (0..<12).contains(p.key), scales.indices.contains(p.mode),
      (1...256).contains(p.progression.count),
      p.progression.allSatisfy({ (0...6).contains($0.degree) && (1...64).contains($0.beats) }),
      p.mix.count == 16, p.mix.allSatisfy({ (0...1).contains($0.volume) }),
      (0...1).contains(p.cohesion),
      macros.allSatisfy({ (0...1).contains(p.global[$0] ?? -1) }),
      p.nodes.count <= 256, Set(p.nodes.map(\.id)).count == p.nodes.count,
      ["Harmony", "Clock"].allSatisfy({ kind in p.nodes.filter { $0.kind == kind }.count == 1 })
    else { throw PatchError.invalid("Invalid project settings or duplicate nodes") }
    var map = [Int: Block]()
    for n in p.nodes {
      guard let b = blocks[n.kind], (0...1_000_000_000).contains(n.id), abs(n.x) < 1e8,
        abs(n.y) < 1e8,
        n.values.allSatisfy({ key, v in
          if key == "Enabled" { return (0...1).contains(v) }
          return b.params.contains { $0.name == key && $0.range.contains(v) }
        }),
        n.links.values.allSatisfy(macros.contains)
      else { throw PatchError.invalid("Invalid block or parameter: " + n.kind) }
      map[n.id] = b
    }
    for node in p.nodes {
      guard let rule = node.interaction else { continue }
      guard isVoice(node.kind), rule.source != node.id,
        map[rule.source]?.category == .generator, map[rule.source]?.outputs.contains(.notes) == true,
        (0...1).contains(rule.amount)
      else { throw PatchError.invalid("Invalid Conductor interaction") }
    }
    var used = [Int: Set<Port>]()
    var consumers = [Int: [Edge]]()
    for e in p.edges {
      guard map[e.from]?.outputs.contains(e.port) == true,
        map[e.to]?.inputs.contains(e.port) == true, used[e.to, default: []].insert(e.port).inserted
      else { throw PatchError.invalid("Incompatible or occupied input") }
      consumers[e.from, default: []].append(e)
    }
    // Keep the original tie-break (project order) for simultaneous MIDI events.
    var sorted = [Node]()
    var rest = p.nodes
    while !rest.isEmpty {
      guard let i = rest.firstIndex(where: { used[$0.id]?.isEmpty != false })
      else { throw PatchError.invalid("Feedback loops are not allowed") }
      let node = rest.remove(at: i)
      sorted.append(node)
      for edge in consumers[node.id] ?? [] { used[edge.to]?.remove(edge.port) }
    }
    return sorted
  }
}

// Only the LFO target can change between edits on the clock queue.
struct RenderNode {
  let node: Node
  let block: Block
  let values: [String: Double]
  let target: Parameter?

  init(_ node: Node, _ project: Project, _ registry: Registry) {
    self.node = node
    let block = registry.blocks[node.kind]!
    self.block = block
    target = block.params.first { $0.name == node.target }.map(node.modulationParameter)
    var values = [String: Double]()
    for param in block.params {
      if let link = node.links[param.name], param.linkable, let x = project.global[link] {
        values[param.name] = node.modulationParameter(param).scaled(x)
      } else {
        values[param.name] = node.values[param.name] ?? param.initial
      }
    }
    self.values = values
  }
}

extension Node {
  var originalChoiceLimits: [String: Int] {
    switch kind {
    case "Drum": return ["Rhythm Pattern": 6]
    case "Bass": return ["Rhythm": 3]
    case "Arpeggiator": return ["Direction": 3, "Rate": 3]
    case "Pad": return ["Voicing": 3]
    default: return [:]
    }
  }

  fileprivate func modulationParameter(_ p: Parameter) -> Parameter {
    guard legacyChoices?.contains(p.name) == true, let last = originalChoiceLimits[p.name] else {
      return p
    }
    return Parameter(p.name, p.initial, 0...Double(last), p.step)
  }
}

extension Parameter {
  func scaled(_ x: Double) -> Double {
    range.lowerBound + x * (range.upperBound - range.lowerBound)
  }
}

package final class Engine {
  let registry: Registry
  private var order: [RenderNode]
  var incoming: [Int: [Edge]]
  var state = [Int: Memory]()
  var scheduler = Scheduler()
  package private(set) var performance = Performance()
  private var liveMode = LiveMode.groove
  private var conductor: Conductor
  private var memory = EnsembleMemory()
  var budgets = [Int32: Budget]()
  package private(set) var tick = 0, seconds = 0.0, project: Project
  // The project holds the requested settings. Only the transport advances this snapshot.
  private(set) var disabledNodes: Set<Int>
  package private(set) var activity = [Int: Int]()
  package private(set) var levels = [Int: Double]()
  package var devices: Set<Int32> {
    Set(
      project.nodes.filter { registry.category($0.kind) == .output }.map {
        $0.device ?? project.device
      }
    ).union([project.device])
  }
  package init(
    _ p: Project, registry: Registry = Registry(), prepared: Performance = Performance()
  ) throws {
    performance = prepared
    self.registry = registry
    project = p
    disabledNodes = p.disabledNodes
    order = try registry.compile(p).map { RenderNode($0, p, registry) }
    incoming = Dictionary(grouping: p.edges, by: \.to)
    conductor = Conductor(order, inputs: incoming, disabled: disabledNodes, project: p)
  }

  private func refreshRoutes() {
    conductor = Conductor(order, inputs: incoming, disabled: disabledNodes, project: project)
    memory.retain(conductor.ensemble.sources)
  }

  func setCohesion(_ amount: Double) {
    guard (0...1).contains(amount) else { return }
    project.cohesion = amount
  }

  package func update(_ p: Project) throws -> [Message] {
    let sorted = try registry.compile(p)
    let old = project
    var messages = [Message]()
    if old.sync && (!p.sync || p.device != old.device) {
      messages.append(Message(old.device, -1, [252]))
    }
    if tick > 0 && p.sync && (!old.sync || p.device != old.device) {
      messages.append(Message(p.device, -1, [250]))
    }
    // Invalidate only descendants of changed connections. Editing a drum
    // cable must not cut off sustained chords on a different branch.
    let nextInputs = Dictionary(grouping: p.edges, by: \.to)
    let previous = Dictionary(uniqueKeysWithValues: old.nodes.map { ($0.id, $0) })
    var changed = Set(old.nodes.map(\.id)).subtracting(p.nodes.map(\.id))
    disabledNodes.subtract(changed)
    for n in sorted {
      guard let prev = previous[n.id], prev.kind == n.kind else {
        changed.insert(n.id)
        if n.enabled { disabledNodes.remove(n.id) } else { disabledNodes.insert(n.id) }
        continue
      }
      let rewired = (nextInputs[n.id] ?? []) != (incoming[n.id] ?? [])
      let newHarmony = n.kind == "Harmony" && p.context(tick) != old.context(tick)
      let redirected =
        registry.category(n.kind) == .output
        && (prev.device ?? old.device) != (n.device ?? p.device)
      let controls = ["Channel", "CC Number"]
      let rerouted = controls.contains { prev.values[$0] != n.values[$0] }
      let padOctave = n.kind == "Pad" && (prev.values["Octave"] ?? 3) != (n.values["Octave"] ?? 3)
      if rewired || newHarmony || redirected || rerouted || padOctave {
        changed.insert(n.id)
      }
    }
    if p.beats != old.beats || p.unit != old.unit { performance.endSection() }
    project = p
    order = sorted.map { RenderNode($0, p, registry) }
    incoming = nextInputs
    refreshRoutes()
    return messages + invalidate(changed)
  }

  private func descendants(_ roots: Set<Int>) -> Set<Int> {
    var changed = roots
    // Topological order lets us reach every affected output in a single pass.
    for item in order
    where incoming[item.node.id]?.contains(where: { changed.contains($0.from) }) == true {
      changed.insert(item.node.id)
    }
    return changed
  }

  private func invalidate(_ roots: Set<Int>) -> [Message] {
    let changed = descendants(roots)
    for id in changed {
      state[id] = nil
      activity[id] = nil
      levels[id] = nil
    }
    func cancel(_ m: Message) -> Bool {
      changed.contains(m.source) || !project.audible(m.channel)
        || project.mix[m.channel].volume == 0
    }
    return scheduler.lift(where: cancel) + scheduler.cancelNotes(where: cancel)
  }

  package func trigger(_ mode: LiveMode, bars: Int = 4) {
    editQueue(.append(mode, bars: bars))
  }

  package func editQueue(_ edit: QueueEdit) {
    performance.edit(edit)
  }

  package func setAutoFill(_ interval: Int) {
    performance.setAutoFill(interval)
  }

  private func advancePerformance() -> [Message] {
    performance.advance(at: tick, project: project)
    let mode = performance.active?.effectiveMode(at: tick) ?? .groove
    guard mode != liveMode else { return [] }
    liveMode = mode
    if mode == .cut {
      memory = EnsembleMemory()
      // Rearticulate sustained chords and pedal CCs when notes resume.
      for item in order where item.node.kind == "Pad" {
        if project.cohesion > 0 {
          // Reset the gate but retain the last voicing as a pitch reference.
          state[item.node.id]?.time = -1
        } else {
          state[item.node.id] = nil
        }
      }
      return scheduler.lift() + scheduler.cancelNotes { _ in true }
    }
    // Keep unrelated pads, modulation and program-change memory intact.
    let silent = order.filter { mode.silences($0.node.kind) }.map { $0.node.id }
    guard !silent.isEmpty else { return [] }
    let outputs = descendants(Set(silent))
    return scheduler.cancelNotes { outputs.contains($0.source) }
  }
  package func next() -> [Message] {
    var releases = [Message]()
    if tick % project.bar == 0 {
      let requested = project.disabledNodes
      if requested != disabledNodes {
        releases = invalidate(disabledNodes.symmetricDifference(requested))
        disabledNodes = requested
        refreshRoutes()
      }
    }
    releases += advancePerformance()
    var signals = [Int: [Port: Signal]]()
    var events = [Message]()
    if project.sync {
      if tick == 0 { events.append(Message(project.device, -1, [250])) }
      if tick % 4 == 0 { events.append(Message(project.device, -1, [248])) }
    }
    let useRoles = liveMode == .interlude && project.cohesion > 0
    var alternateArp = false
    for item in order where !disabledNodes.contains(item.node.id) {
      let n = item.node
      let b = item.block
      if liveMode.silences(n.kind) { continue }
      var inputs = [Port: Signal]()
      for e in incoming[n.id] ?? [] {
        inputs[e.port] = signals[e.from]?[e.port]
        if e.port == .rhythm && inputs[.rhythm] == nil { inputs[.rhythm] = .rhythm(0) }
      }
      if b.inputs.contains(.clock) && inputs[.clock] == nil { continue }
      var v = item.values
      if let target = item.target, case .modulation(let x) = inputs[.modulation] {
        v[target.name] = target.scaled(x)
      }
      let f = Frame(
        p: project, n: n, t: tick, seconds: seconds, inputs: inputs, values: v,
        section: performance.active,
        alternateArp: useRoles
          ? (n.kind == "Arpeggiator" && conductor.isAlternate(n.id)) : alternateArp)
      if !useRoles, liveMode == .interlude, n.kind == "Arpeggiator", inputs[.chord] != nil {
        alternateArp.toggle()
      }
      if liveMode == .cut, n.kind == "MIDI CC Output", [64, 66, 69].contains(f.int("CC Number")) {
        state[n.id] = nil
        continue
      }
      let out = b.render(f, &state[n.id, default: Memory()])
      if !out.isEmpty {
        signals[n.id] = out
        activity[n.id] = tick
      }
      if case .modulation(let x) = out[.modulation] { levels[n.id] = x }
      if case .midi(let batch) = out[.midi] { events += batch }
    }
    if let section = performance.active {
      conductor.arrange(
        &events, at: tick, project: project, section: section, next: performance.queue.first?.mode)
    }
    events.removeAll { m in
      m.source >= 0 && !budgets[m.device, default: Budget()].allow(m, at: seconds)
    }
    defer {
      tick += 1
      seconds += project.interval
    }
    let ensemble = conductor.ensemble
    let emitted = scheduler.process(events, at: tick) { due in
      ensemble.resolve(&due, at: tick, project: project, memory: memory)
    }
    memory.observe(emitted, at: tick, ensemble: ensemble)
    return releases + emitted
  }
  package func stop(panic: Bool = false) -> [Message] {
    var events = scheduler.lift()
    events += scheduler.release()
    if panic {
      for d in devices.sorted() {
        for c in 0..<16 {
          for cc in [64, 66, 69, 123, 120] { events.append(Message(d, -1, [176 + c, cc, 0])) }
        }
      }
    }
    if project.sync { events.append(Message(project.device, -1, [252])) }
    tick = 0
    performance = Performance()
    liveMode = .groove
    disabledNodes = project.disabledNodes
    refreshRoutes()
    seconds = 0
    scheduler = Scheduler()
    memory = EnsembleMemory()
    budgets = [:]
    state = [:]
    activity = [:]
    levels = [:]
    return events
  }
}
