import Foundation

package enum Electribe {
  package static let controls = [
    7: "Amp Level", 10: "Amp Pan", 71: "Filter Resonance", 72: "EG Decay/Release", 73: "EG Attack",
    74: "Filter Cutoff", 80: "Osc Pitch", 81: "Osc Glide", 82: "Osc Edit",
    83: "Filter EG Intensity", 85: "Modulation Depth", 86: "Modulation Speed", 87: "Insert FX Edit",
    102: "Master FX X", 103: "Master FX Y",
  ]
}
package struct Message: Equatable {
  package let device: Int32
  package let source: Int
  package let bytes: [UInt8]
  var duration: Int
  var delay: Int
  package var channel: Int { Int(bytes[0] & 15) }
  package init(_ device: Int32, _ source: Int, _ data: [Int], _ duration: Int = 0, _ delay: Int = 0)
  {
    self.device = device
    self.source = source
    self.bytes = data.map { UInt8(clamping: $0) }
    self.duration = duration
    self.delay = delay
  }
}
package protocol Transport { func send(_ messages: [Message]) }
package final class VirtualReceiver: Transport {
  package private(set) var events: [Message] = []
  package init() {}
  package func send(_ messages: [Message]) {
    events += messages
    if events.count > 8192 { events.removeFirst(4096) }
  }
}
struct Scheduler {
  struct Voice {
    let message: Message
    let end: Int
  }
  var active: [Voice] = []
  var pedals = [Message]()
  mutating func lift(where matches: (Message) -> Bool = { _ in true }) -> [Message] {
    var resets = [Message]()
    pedals.removeAll { m in
      guard matches(m) else { return false }
      resets.append(Message(m.device, m.source, [176 + m.channel, Int(m.bytes[1]), 0]))
      return true
    }
    return resets
  }
  var pending: [Int: [Message]] = [:]
  mutating func release(where matches: (Message) -> Bool = { _ in true }) -> [Message] {
    var off: [Message] = []
    active.removeAll { v in
      let m = v.message
      guard matches(m) else { return false }
      off.append(Message(m.device, m.source, [128 + m.channel, Int(m.bytes[1]), 64]))
      return true
    }
    return off
  }
  mutating func cancelNotes(where matches: (Message) -> Bool) -> [Message] {
    for tick in Array(pending.keys) { pending[tick]?.removeAll(where: matches) }
    return release(where: matches)
  }
  mutating func process(
    _ input: [Message], at tick: Int, arrange: (inout [Message]) -> Void = { _ in }
  ) -> [Message] {
    var due = pending.removeValue(forKey: tick) ?? []
    for m in input {
      if m.delay > 0 { pending[tick + m.delay, default: []].append(m) } else { due.append(m) }
    }
    arrange(&due)
    var out: [Message] = []
    while let v = active.first(where: { $0.end <= tick }) { out += release { $0 == v.message } }
    for m in due {
      if m.bytes[0] >> 4 == 11 && [64, 66, 69].contains(m.bytes[1]) {
        pedals.removeAll { $0.device == m.device && $0.bytes.prefix(2) == m.bytes.prefix(2) }
        if m.bytes[2] >= 64 { pedals.append(m) }
      }
      if m.duration > 0 {
        out += release { $0.device == m.device && $0.bytes.prefix(2) == m.bytes.prefix(2) }
        let voices = active.filter { $0.message.device == m.device }
        let part = voices.filter { $0.message.channel == m.channel }
        if let steal = part.count >= 4 ? part.first : voices.count >= 24 ? voices.first : nil {
          out += release { $0 == steal.message }
        }
        active.append(Voice(message: m, end: tick + m.duration))
      }
      out.append(m)
    }
    return out
  }
}
