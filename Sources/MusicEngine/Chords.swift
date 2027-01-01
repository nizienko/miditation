package enum ChordQuality: String, Codable, CaseIterable {
  case triad, seventh
  case major, minor, diminished, augmented, sus2, sus4
  case major6, minor6, major7, minor7, dominant7, halfDiminished7, diminished7
  case add9, minorAdd9

  // Only the two automatic choices derive their intervals from the current mode.
  private func shape(_ scale: [Int], _ d: Int) -> (String, [Int]) {
    switch self {
    case .triad, .seventh:
      let third = scale[d + 2] - scale[d]
      let fifth = scale[d + 4] - scale[d]
      let seventh = scale[d + 6] - scale[d]
      if self == .triad {
        return (fifth == 6 ? "°" : third == 3 ? "m" : "", [0, third, fifth])
      }
      let suffix = fifth == 6 ? "m7♭5" : third == 3 ? "m7" : seventh == 11 ? "maj7" : "7"
      return (suffix, [0, third, fifth, seventh])
    case .major: return ("", [0, 4, 7])
    case .minor: return ("m", [0, 3, 7])
    case .diminished: return ("°", [0, 3, 6])
    case .augmented: return ("+", [0, 4, 8])
    case .sus2: return ("sus2", [0, 2, 7])
    case .sus4: return ("sus4", [0, 5, 7])
    case .major6: return ("6", [0, 4, 7, 9])
    case .minor6: return ("m6", [0, 3, 7, 9])
    case .major7: return ("maj7", [0, 4, 7, 11])
    case .minor7: return ("m7", [0, 3, 7, 10])
    case .dominant7: return ("7", [0, 4, 7, 10])
    case .halfDiminished7: return ("m7♭5", [0, 3, 6, 10])
    case .diminished7: return ("°7", [0, 3, 6, 9])
    case .add9: return ("add9", [0, 4, 7, 14])
    case .minorAdd9: return ("m(add9)", [0, 3, 7, 14])
    }
  }

  package func chord(_ scale: [Int], degree: Int) -> (name: String, pitches: [Int]) {
    let root = scale[degree]
    let (suffix, intervals) = shape(scale, degree)
    return (keys[root % 12] + suffix, intervals.map { root + $0 })
  }
}

extension Project {
  static let opening = [Segment(0), Segment(5), Segment(2), Segment(6)]
  static let continuation = [
    Segment(3, quality: .seventh), Segment(5, quality: .seventh), Segment(0), Segment(6),
  ]

  package mutating func appendFourChords() {
    guard progression.count <= 252 else { return }
    let phrase = (progression.count / 4).isMultiple(of: 2) ? Self.opening : Self.continuation
    progression += phrase.map { Segment($0.degree, beats, quality: $0.quality) }
  }
}
