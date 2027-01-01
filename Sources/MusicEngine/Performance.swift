import Foundation

package enum LiveMode: String, CaseIterable {
  case fill = "Fill"
  case interlude = "Interlude"
  case breakdown = "Breakdown"
  case build = "Build"
  case drop = "Drop"
  case cut = "Cut"
  case groove = "Groove"

  func silences(_ kind: String) -> Bool {
    switch self {
    case .cut: return ["Drum", "Bass", "Arpeggiator", "Melody", "Pad"].contains(kind)
    case .breakdown: return kind == "Drum" || kind == "Bass"
    case .build: return kind == "Bass"
    default: return false
    }
  }

  package var onBeat: Bool { self == .cut || self == .groove }
}

package struct LiveSection: Equatable {
  package let mode: LiveMode
  package let start, duration: Int

  package func progress(at tick: Int) -> Double {
    min(1, max(0, Double(tick - start) / Double(duration)))
  }

  func buildRate(at tick: Int) -> Int {
    let fraction = progress(at: tick)
    return fraction < 0.5 ? 48 : fraction < 0.75 ? 24 : 12
  }

  // Leave a short breath before the downbeat, even in a very short meter.
  func effectiveMode(at tick: Int) -> LiveMode {
    if mode == .build && tick >= start + duration - min(ppq / 2, duration / 8) { return .cut }
    return mode
  }
}

package struct LiveCue: Identifiable, Equatable {
  package let id = UUID()
  package let mode: LiveMode
  package let bars: Int

  fileprivate init(_ mode: LiveMode, bars: Int) {
    self.mode = mode
    self.bars = mode == .fill || mode == .cut ? 1 : min(8, max(1, bars))
  }
}

package enum QueueEdit {
  case append(LiveMode, bars: Int)
  case remove(LiveCue.ID)
  case move(LiveCue.ID, earlier: Bool)
  case clear
}

// During playback only the clock queue edits this state. IDs keep stale UI
// actions from changing a different cue when the transport consumes the head.
package struct Performance {
  package private(set) var active: LiveSection?
  package private(set) var queue: [LiveCue] = []
  package private(set) var returningToGroove = false
  package private(set) var autoFill = 0

  package init() {}

  package mutating func edit(_ edit: QueueEdit) {
    switch edit {
    case .append(.groove, _):
      queue.removeAll()
      returningToGroove = active != nil
    case .append(let mode, let bars):
      queue.append(LiveCue(mode, bars: bars))
    case .remove(let id):
      queue.removeAll { $0.id == id }
    case .move(let id, let earlier):
      guard let index = queue.firstIndex(where: { $0.id == id }) else { return }
      let other = index + (earlier ? -1 : 1)
      if queue.indices.contains(other) { queue.swapAt(index, other) }
    case .clear:
      queue.removeAll()
    }
  }

  mutating func setAutoFill(_ interval: Int) {
    autoFill = [4, 8, 16].contains(interval) ? interval : 0
  }

  mutating func endSection() {
    active = nil
    returningToGroove = false
  }

  mutating func advance(at tick: Int, project: Project) {
    guard tick % project.beat == 0 else { return }
    let downbeat = tick % project.bar == 0
    if returningToGroove {
      endSection()
      if queue.isEmpty { return }
    }
    if let section = active {
      guard tick >= section.start + section.duration else { return }
      active = nil
      // An explicit successor wins over the automatic one-bar Drop.
      if section.mode == .build && queue.isEmpty {
        active = LiveSection(mode: .drop, start: tick, duration: project.bar)
        return
      }
    }
    if let cue = queue.first {
      guard downbeat || cue.mode.onBeat else { return }
      queue.removeFirst()
      let length = cue.mode.onBeat ? project.beat : project.bar * cue.bars
      active = LiveSection(mode: cue.mode, start: tick, duration: length)
    } else if downbeat, autoFill > 0, (tick / project.bar + 1) % autoFill == 0 {
      active = LiveSection(mode: .fill, start: tick, duration: project.bar)
    }
  }
}

extension Frame {
  var mode: LiveMode { section?.mode ?? .groove }
  var progress: Double { section?.progress(at: t) ?? 0 }
  var barTick: Int { t % p.bar }

  // Use the existing instrument, port and velocity. An attached rhythm still
  // owns the trigger grid, including rests from an unpowered rhythm source.
  func liveDrumHit(_ usual: Bool, instrument: Int) -> Bool {
    let kick = instrument == 0
    switch mode {
    case .fill:
      guard barTick >= p.bar / 2 else { return usual }
      let ending = barTick >= p.bar - min(p.beat, p.bar / 2)
      if kick { return usual || barTick == p.bar - 48 }
      if ending { return instrument == 1 || random(12) < 0.8 }
      return usual || random(13) < 0.4
    case .interlude:
      return kick ? barTick == 0 : instrument >= 2 && usual && barTick % 48 == 0
    case .build:
      if kick { return progress < 0.5 && barTick % p.beat == 0 }
      let spacing = progress < 0.5 ? 96 : progress < 0.75 ? 48 : 24
      return barTick % spacing == 0
    case .drop:
      return kick ? barTick % p.beat == 0 : usual || barTick == 0 && instrument >= 2
    default: return usual
    }
  }

  func liveVelocity(_ velocity: Int) -> Int {
    let gain: Double
    switch mode {
    case .fill where n.kind == "Drum" && progress >= 0.5:
      gain = (0.65 + 0.55 * progress) * (step % 2 == 0 ? 1 : 0.84)
    case .interlude:
      switch n.kind {
      case "Melody": gain = answering ? 0.65 : 1.18
      case "Arpeggiator": gain = arpLead ? 1.12 : 0.58
      default: gain = 0.72
      }
    case .breakdown: gain = 0.74
    case .build: gain = 0.55 + progress * 0.68
    case .drop: gain = barTick == 0 ? 1.22 : 1.06
    default: return velocity
    }
    return Int((Double(velocity) * gain).rounded())
  }

  var answering: Bool { barTick >= p.bar / 2 }

  // Alternate connected arpeggiators can take the call even without Melody.
  var arpLead: Bool { answering != alternateArp }

  func liveArpRate(_ usual: Int) -> Int {
    switch mode {
    case .interlude: return arpLead ? 24 : 96
    case .breakdown: return max(96, usual)
    case .build: return section?.buildRate(at: t) ?? usual
    default: return usual
    }
  }
}
