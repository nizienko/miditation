// The last emitted onset per source is enough for Complement's one-beat window.
// Keep it outside Conductor so editing an unrelated block doesn't restart the phrase.
struct EnsembleMemory {
  private(set) var lastAttack = [Int: Int]()

  mutating func retain(_ sources: Set<Int>) {
    lastAttack = lastAttack.filter { sources.contains($0.key) }
  }

  mutating func observe(_ emitted: [Message], at tick: Int, ensemble: Ensemble) {
    guard !ensemble.sources.isEmpty else { return }
    for message in emitted where message.duration > 0 {
      if let voice = ensemble.routes[message.source], ensemble.sources.contains(voice) {
        lastAttack[voice] = tick
      }
    }
  }
}

struct Ensemble {
  let routes: [Int: Int]  // Output ID to generator ID, including Transpose branches.
  let sources: Set<Int>
  private var rules = [(target: Int, rule: Interaction)]()

  init(routes: [Int: Int], project: Project) {
    self.routes = routes
    let audible = Set(routes.values)
    var links = [Int: Interaction]()
    for node in project.nodes where audible.contains(node.id) {
      if let rule = node.interaction, rule.amount > 0, audible.contains(rule.source) {
        links[node.id] = rule
      }
    }
    sources = Set(links.values.map(\.source))
    // Resolve upstream parts first. Stable IDs break ties in mutual relationships.
    func visit(_ target: Int) {
      guard let rule = links.removeValue(forKey: target) else { return }
      visit(rule.source)
      rules.append((target, rule))
    }
    for target in links.keys.sorted() { visit(target) }
  }

  // At this point swung and straight attacks due together share one batch. Only
  // attacks can be removed, before retriggers, note stealing and Note Off creation.
  func resolve(
    _ due: inout [Message], at tick: Int, project p: Project, memory: EnsembleMemory
  ) {
    guard !rules.isEmpty, p.cohesion > 0, due.contains(where: { $0.duration > 0 }) else { return }
    var playing = Set<Int>()
    for message in due where message.duration > 0 {
      if let voice = routes[message.source] { playing.insert(voice) }
    }
    var protected = Set<Int>()
    var accents = [Int: Double]()
    for (target, rule) in rules where playing.contains(target) && !protected.contains(target) {
      let simultaneous = playing.contains(rule.source)
      let strength = p.cohesion * rule.amount
      if !simultaneous {
        guard rule.mode == .complement, let last = memory.lastAttack[rule.source] else { continue }
        // Leave the first half-beat open, then bring out the answering notes.
        if tick - last >= p.beat / 2 {
          if tick - last < p.beat { accents[target] = strength }
          continue
        }
      }
      if counterRandom(seed: p.seed, node: target, index: tick, stream: 48) < strength {
        playing.remove(target)
        // A reciprocal rule must not silence both voices.
        if simultaneous { protected.insert(rule.source) }
      }
    }
    due.removeAll { message in
      guard message.duration > 0, let voice = routes[message.source] else { return false }
      return !playing.contains(voice)
    }
    if accents.isEmpty { return }
    for i in due.indices where due[i].duration > 0 {
      let m = due[i]
      guard let voice = routes[m.source], let amount = accents[voice] else { continue }
      let velocity = min(127, Int((Double(m.bytes[2]) * (1 + 0.25 * amount)).rounded()))
      due[i] = Message(
        m.device, m.source, [Int(m.bytes[0]), Int(m.bytes[1]), velocity], m.duration, m.delay)
    }
  }
}
