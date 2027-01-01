import Foundation

extension Project {
  package static func open(_ data: Data) throws -> Project {
    var p = try JSONDecoder().decode(Project.self, from: data)
    for i in p.nodes.indices where p.nodes[i].legacyChoices == nil {
      let node = p.nodes[i]
      p.nodes[i].legacyChoices = node.originalChoiceLimits.keys.filter {
        node.links[$0] != nil || node.target == $0
      }.sorted()
    }
    _ = try Registry().compile(p)
    return p
  }
  package func json() throws -> Data {
    _ = try Registry().compile(self)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(self)
  }

  // SMF format 1. Preserve simultaneous events in scheduler order within each channel.
  package func midi(bars: Int) throws -> Data {
    guard (1...256).contains(bars) else { throw PatchError.invalid("Choose 1 to 256 bars") }
    let engine = try Engine(self)
    let length = bars * bar
    var tracks = Array(repeating: Track(), count: 17)
    tracks[0].add([255, 81, 3] + bytes(Int((60_000_000 / bpm).rounded()), 3), at: 0)
    tracks[0].add([255, 88, 4, UInt8(beats), UInt8(unit.trailingZeroBitCount), 24, 8], at: 0)
    for tick in 0...length {
      let messages = tick == length ? engine.stop() : engine.next()
      for message in messages where message.bytes[0] < 240 {
        tracks[message.channel + 1].add(message.bytes, at: tick)
      }
    }
    var file = Data("MThd".utf8)
    file.append(contentsOf: [0, 0, 0, 6, 0, 1, 0, 17, 0, 96])
    for var track in tracks {
      track.add([255, 47, 0], at: length)
      file.append(Data("MTrk".utf8))
      file.append(contentsOf: bytes(track.data.count, 4))
      file.append(track.data)
    }
    return file
  }
}
private func bytes(_ value: Int, _ count: Int) -> [UInt8] {
  (0..<count).reversed().map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
}
private struct Track {
  var data = Data()
  var last = 0
  mutating func add(_ event: [UInt8], at tick: Int) {
    var delta = tick - last
    var encoded = [UInt8(delta & 127)]
    while delta >= 128 {
      delta >>= 7
      encoded.append(UInt8(delta & 127) | 128)
    }
    data.append(contentsOf: encoded.reversed())
    data.append(contentsOf: event)
    last = tick
  }
}
