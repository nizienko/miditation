import CoreMIDI
import Foundation
import MusicEngine

final class MIDI {
  private var client = MIDIClientRef(), port = MIDIPortRef()
  private let receiver = VirtualReceiver()
  private var endpoints = [Int32: MIDIEndpointRef]()
  private let lock = NSLock()
  private(set) var error: String?
  init() {
    let status = MIDIClientCreateWithBlock("Miditation" as CFString, &client) { _ in }
    guard status == noErr, MIDIOutputPortCreate(client, "Output" as CFString, &port) == noErr else {
      error = "Core MIDI unavailable. Virtual receiver only."
      return
    }
  }
  deinit { if client != 0 { MIDIClientDispose(client) } }
  func scan() -> [Int32: String] {
    var names: [Int32: String] = [0: "Virtual Receiver"]
    var map = [Int32: MIDIEndpointRef]()
    guard port != 0 else { return names }
    for i in 0..<MIDIGetNumberOfDestinations() {
      let d = MIDIGetDestination(i)
      var id: Int32 = 0
      var offline: Int32 = 0
      var label: Unmanaged<CFString>?
      MIDIObjectGetIntegerProperty(d, kMIDIPropertyOffline, &offline)
      guard offline == 0, MIDIObjectGetIntegerProperty(d, kMIDIPropertyUniqueID, &id) == noErr,
        id != 0
      else { continue }
      MIDIObjectGetStringProperty(d, kMIDIPropertyDisplayName, &label)
      names[id] = label.map { $0.takeRetainedValue() as String } ?? "MIDI \(id)"
      map[id] = d
    }
    lock.lock()
    endpoints = map
    lock.unlock()
    return names
  }
  func send(_ batch: [Message]) -> String? {
    lock.lock()
    let map = endpoints
    lock.unlock()
    var failure: String?
    for m in batch {
      if m.device == 0 {
        receiver.send([m])
        continue
      }
      guard let endpoint = map[m.device] else {
        failure = "MIDI destination disconnected"
        continue
      }
      var packets = MIDIPacketList()
      let result = withUnsafeMutablePointer(to: &packets) { list -> OSStatus in
        let cursor = MIDIPacketListInit(list)
        return m.bytes.withUnsafeBufferPointer { bytes -> OSStatus in
          // One short MIDI 1.0 message fits in the inline packet buffer.
          guard (1...3).contains(bytes.count), let data = bytes.baseAddress else { return -1 }
          _ = MIDIPacketListAdd(
            list, MemoryLayout<MIDIPacketList>.size, cursor, 0, bytes.count, data)
          return MIDISend(port, endpoint, list)
        }
      }
      if result != noErr { failure = "MIDI send error \(result)" }
    }
    return failure
  }
}
