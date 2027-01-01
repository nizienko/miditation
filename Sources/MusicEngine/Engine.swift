import Foundation

extension Registry {
  func compile(_ p: Project) throws -> [Node] {
    guard p.version == 1, (30...300).contains(p.bpm), (1...16).contains(p.beats),
      [2, 4, 8, 16].contains(p.unit), (0...1).contains(p.swing),
      (0..<12).contains(p.key), scales.indices.contains(p.mode),
      (1...256).contains(p.progression.count),
      p.progression.allSatisfy({ (0...6).contains($0.degree) && (1...64).contains($0.beats) }),
      p.mix.count == 16, p.mix.allSatisfy({ (0...1).contains($0.volume) }),
      macros.allSatisfy({ (0...1).contains(p.global[$0] ?? -1) }),
      p.nodes.count <= 256, Set(p.nodes.map(\.id)).count == p.nodes.count,
      ["Harmony", "Clock"].allSatisfy({ kind in p.nodes.filter { $0.kind == kind }.count == 1 })
    else { throw PatchError.invalid("Invalid project settings or duplicate nodes") }
    var map = [Int: Block]()
    for n in p.nodes {
      guard let b = blocks[n.kind], (0...1_000_000_000).contains(n.id), abs(n.x) < 1e8,
        abs(n.y) < 1e8,
        n.values.allSatisfy({ key, v in b.params.contains { $0.name == key && $0.range.contains(v) }
        }),
        n.links.values.allSatisfy(macros.contains)
      else { throw PatchError.invalid("Invalid block or parameter: " + n.kind) }
      map[n.id] = b
    }
    var used = [Int: Set<Port>]()
    for e in p.edges {
      guard map[e.from]?.outputs.contains(e.port) == true,
        map[e.to]?.inputs.contains(e.port) == true, used[e.to, default: []].insert(e.port).inserted
      else { throw PatchError.invalid("Incompatible or occupied input") }
    }
    var sorted = [Node]()
    var rest = p.nodes
    while !rest.isEmpty {
      guard
        let i = rest.firstIndex(where: { n in
          !p.edges.contains { e in e.to == n.id && rest.contains { $0.id == e.from } }
        })
      else { throw PatchError.invalid("Feedback loops are not allowed") }
      sorted.append(rest.remove(at: i))
    }
    return sorted
  }
}
package final class Engine {
  let registry: Registry
  var order: [Node]
  var incoming: [Int: [Edge]]
  var state = [Int: Memory]()
  var scheduler = Scheduler()
  var budgets = [Int32: Budget]()
  package private(set) var tick = 0, seconds = 0.0, project: Project
  package private(set) var activity = [Int: Int]()
  package private(set) var levels = [Int: Double]()
  package var devices: Set<Int32> {
    Set(
      project.nodes.filter { registry.category($0.kind) == .output }.map {
        $0.device ?? project.device
      }
    ).union([project.device])
  }
  package init(_ p: Project, registry: Registry = Registry()) throws {
    self.registry = registry
    project = p
    order = try registry.compile(p)
    incoming = Dictionary(grouping: p.edges, by: \.to)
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
    for n in sorted {
      guard let prev = previous[n.id] else {
        changed.insert(n.id)
        continue
      }
      let inputs = nextInputs[n.id] ?? []
      let upstream =
        inputs != (incoming[n.id] ?? []) || inputs.contains { changed.contains($0.from) }
      let newHarmony = n.kind == "Harmony" && p.context(tick) != old.context(tick)
      let redirected =
        registry.category(n.kind) == .output
        && (prev.device ?? old.device) != (n.device ?? p.device)
      let controls = ["Channel", "CC Number", "Enabled"]
      let rerouted = controls.contains { prev.values[$0] != n.values[$0] }
      if upstream || newHarmony || redirected || rerouted || prev.kind != n.kind {
        changed.insert(n.id)
      }
    }
    for id in changed {
      state[id] = nil
      activity[id] = nil
      levels[id] = nil
    }
    func cancel(_ m: Message) -> Bool {
      changed.contains(m.source) || !p.audible(m.channel) || p.mix[m.channel].volume == 0
    }
    messages += scheduler.lift(where: cancel)
    messages += scheduler.release(where: cancel)
    for k in Array(scheduler.pending.keys) { scheduler.pending[k]?.removeAll(where: cancel) }
    project = p
    order = sorted
    incoming = nextInputs
    return messages
  }
  package func next() -> [Message] {
    var signals = [Int: [Port: Signal]]()
    var events = [Message]()
    if project.sync {
      if tick == 0 { events.append(Message(project.device, -1, [250])) }
      if tick % 4 == 0 { events.append(Message(project.device, -1, [248])) }
    }
    for n in order {
      let b = registry.blocks[n.kind]!
      var inputs = [Port: Signal]()
      for e in incoming[n.id] ?? [] {
        inputs[e.port] = signals[e.from]?[e.port]
        if e.port == .rhythm && inputs[.rhythm] == nil { inputs[.rhythm] = .rhythm(0) }
      }
      if b.inputs.contains(.clock) && inputs[.clock] == nil { continue }
      var v = [String: Double]()
      for param in b.params {
        let k = param.name
        v[k] = n.values[k] ?? param.initial
        if param.linkable, let link = n.links[k], let x = project.global[link] {
          v[k] = param.range.lowerBound + x * (param.range.upperBound - param.range.lowerBound)
        }
        if k == n.target, case .modulation(let x) = inputs[.modulation] {
          v[k] = param.range.lowerBound + x * (param.range.upperBound - param.range.lowerBound)
        }
      }
      let f = Frame(p: project, n: n, t: tick, seconds: seconds, inputs: inputs, values: v)
      let out = b.render(f, &state[n.id, default: Memory()])
      if !out.isEmpty {
        signals[n.id] = out
        activity[n.id] = tick
      }
      if case .modulation(let x) = out[.modulation] { levels[n.id] = x }
      if case .midi(let batch) = out[.midi] {
        for m in batch where budgets[m.device, default: Budget()].allow(m, at: seconds) {
          events.append(m)
        }
      }
    }
    defer {
      tick += 1
      seconds += project.interval
    }
    return scheduler.process(events, at: tick)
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
    seconds = 0
    scheduler = Scheduler()
    budgets = [:]
    state = [:]
    activity = [:]
    levels = [:]
    return events
  }
}
