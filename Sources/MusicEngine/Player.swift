import Foundation

package struct Telemetry {
  package var tick = 0
  package var performance = Performance()
  package var disabledNodes = Set<Int>()
  package var activity = [Int: Int]()
  package var levels = [Int: Double]()
  package var pattern = Array(repeating: Array(repeating: 0, count: 16), count: 16)
  package var last = Array(repeating: -100, count: 16)
  package var log = [String]()
  package var counts = [Int: Int]()
  package init() {}
  mutating func record(_ batch: [Message], tick: Int) {
    let step = tick / 24 % 16
    if self.tick / 24 != tick / 24 { for c in 0..<16 { pattern[c][step] = 0 } }
    self.tick = tick
    for m in batch where m.bytes[0] < 240 {
      counts[m.source, default: 0] += 1
      last[m.channel] = tick
      if m.bytes[0] >> 4 == 9 { pattern[m.channel][step] = Int(m.bytes[2]) }
      let hex = m.bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
      log.insert("CH \(m.channel+1)   " + hex, at: 0)
      if log.count > 8 { log.removeLast() }
    }
  }
}

// All engine and transport operations occur on one queue. UI snapshots are throttled.
package final class Player: @unchecked Sendable {
  private let queue = DispatchQueue(label: "miditation.clock", qos: .userInteractive)
  private var timer: DispatchSourceTimer?
  private var engine: Engine?
  private var telemetry = Telemetry()
  private var deadline = 0.0, lastReport = 0.0
  private let send: ([Message]) -> String?
  private let report: (Telemetry, Bool, String?) -> Void
  package init(
    send: @escaping ([Message]) -> String?, report: @escaping (Telemetry, Bool, String?) -> Void
  ) {
    self.send = send
    self.report = report
  }
  package func play(_ p: Project, prepared: Performance = Performance()) {
    queue.async { [self] in
      guard timer == nil else { return }
      do { engine = try Engine(p, prepared: prepared) } catch {
        report(telemetry, false, error.localizedDescription)
        return
      }
      telemetry = Telemetry()
      deadline = ProcessInfo.processInfo.systemUptime
      let source = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
      source.schedule(deadline: .now(), repeating: .milliseconds(1), leeway: .microseconds(100))
      source.setEventHandler { [weak self] in self?.pump() }
      timer = source
      source.resume()
    }
  }
  private func pump() {
    guard let e = engine else { return }
    let now = ProcessInfo.processInfo.systemUptime
    if now - deadline > 0.1 {
      finish(false, "Clock interrupted. Press Play to restart.")
      return
    }
    while deadline <= now {
      let batch = e.next()
      if !batch.isEmpty, let error = send(batch) {
        finish(false, error)
        return
      }
      telemetry.record(batch, tick: e.tick - 1)
      deadline += e.project.interval
    }
    if now - lastReport >= 1 / 25.0 {
      telemetry.performance = e.performance
      telemetry.activity = e.activity
      telemetry.disabledNodes = e.disabledNodes
      telemetry.levels = e.levels
      report(telemetry, true, nil)
      lastReport = now
    }
  }
  package func editQueue(_ edit: QueueEdit) {
    queue.async { [self] in engine?.editQueue(edit) }
  }
  package func setCohesion(_ amount: Double) {
    queue.async { [self] in engine?.setCohesion(amount) }
  }
  package func setAutoFill(_ interval: Int) {
    queue.async { [self] in engine?.setAutoFill(interval) }
  }
  package func update(_ p: Project) {
    queue.async { [self] in
      guard let e = engine else { return }
      do { if let error = send(try e.update(p)) { finish(false, error) } } catch {
        finish(false, error.localizedDescription)
      }
    }
  }
  private func finish(_ panic: Bool, _ reason: String? = nil) {
    timer?.cancel()
    timer = nil
    let batch = engine?.stop(panic: panic) ?? []
    let error = send(batch)
    telemetry.record(batch, tick: telemetry.tick)
    telemetry.performance = Performance()
    engine = nil
    report(telemetry, false, reason ?? error)
  }
  package func stop(_ p: Project, panic: Bool = false) {
    queue.sync {
      if panic && engine == nil { engine = try? Engine(p) }
      finish(panic)
    }
  }
}
