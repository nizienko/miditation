import MusicEngine
import SwiftUI

extension LiveMode {
  fileprivate var hint: String {
    switch self {
    case .fill: return "Drum flourish · 1 bar"
    case .interlude: return "Call & response"
    case .breakdown: return "No drums or bass"
    case .build: return "Roll → next or Drop"
    case .drop: return "Kick + bass accents"
    case .cut: return "Silence · 1 beat"
    case .groove: return "Cancel the queue and return to the patch on the next beat"
    }
  }

  fileprivate var symbol: String {
    switch self {
    case .fill: return "waveform"
    case .interlude: return "music.note.list"
    case .breakdown: return "wind"
    case .build: return "chart.bar.fill"
    case .drop: return "arrow.down.to.line"
    case .cut: return "speaker.slash.fill"
    case .groove: return "arrow.uturn.backward"
    }
  }
}

struct LivePads: View {
  @Bindable var s: Studio
  private let modes: [LiveMode] = [.fill, .interlude, .breakdown, .build, .drop, .cut]

  var body: some View {
    let performance = s.performance
    VStack(spacing: 10) {
      HStack(spacing: 16) {
        Text("LIVE").font(.caption.bold()).foregroundStyle(Color.mintSignal)
        status(performance)
        Spacer()
        Picker("Section bars", selection: $s.sectionBars) {
          ForEach([1, 2, 4, 8], id: \.self) { Text("\($0)").tag($0) }
        }.pickerStyle(.segmented).frame(width: 248)
          .help("Length of the next Interlude, Breakdown, Build or Drop")
        Picker(
          "Auto Fill",
          selection: Binding(
            get: { performance.autoFill }, set: { s.player.setAutoFill($0) })
        ) {
          Text("Off").tag(0)
          ForEach([4, 8, 16], id: \.self) { Text("Every \($0) bars").tag($0) }
        }.frame(width: 196).disabled(!s.playing)
        Button {
          s.editQueue(.append(.groove, bars: 1))
        } label: {
          Label("Groove  0", systemImage: LiveMode.groove.symbol)
        }
        .keyboardShortcut("0", modifiers: [])
        .disabled(!s.playing)
        .help(LiveMode.groove.hint)
      }
      HStack(spacing: 10) {
        ForEach(modes.indices, id: \.self) { index in
          let mode = modes[index]
          let active = performance.active?.mode == mode
          let queued = performance.queue.first?.mode == mode
          let color: Color = active ? .mintSignal : queued ? .orange : .secondary
          Button {
            s.editQueue(.append(mode, bars: s.sectionBars))
          } label: {
            VStack(alignment: .leading, spacing: 6) {
              HStack(spacing: 7) {
                Image(systemName: queued ? "clock" : mode.symbol)
                  .foregroundStyle(queued || active ? color : .mintSignal)
                Text(mode.rawValue).font(.headline)
                Spacer(minLength: 0)
                Text("\(index + 1)").font(.caption.monospaced().bold()).foregroundStyle(color)
                  .frame(width: 19, height: 19)
                  .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
              }
              Text(mode.hint).font(.caption).foregroundStyle(.secondary)
              GeometryReader { proxy in
                Capsule().fill(color.opacity(0.18))
                if active, let section = performance.active {
                  Capsule().fill(Color.mintSignal)
                    .frame(width: proxy.size.width * section.progress(at: s.live.tick))
                }
              }.frame(height: 3)
            }
            .padding(11)
            .background(Color.panel, in: RoundedRectangle(cornerRadius: 9))
            .overlay(
              RoundedRectangle(cornerRadius: 9).stroke(color.opacity(active || queued ? 1 : 0.18))
            )
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [])
          .help("Add \(mode.rawValue) to the end of the queue")
        }
      }
      CueStrip(cues: performance.queue, edit: s.editQueue)
    }
  }

  @ViewBuilder private func status(_ performance: Performance) -> some View {
    if !s.playing {
      if let first = performance.queue.first {
        Text("\(first.mode.rawValue) on Play").foregroundStyle(.orange)
      } else {
        Text("Queue pads before Play").foregroundStyle(.secondary)
      }
    } else {
      HStack(spacing: 8) {
        if let section = performance.active {
          let bar = s.project.bar
          let count = section.duration / bar
          Text(section.mode.rawValue).bold()
          if count > 0 && section.mode != .cut {
            Text("\((s.live.tick - section.start) / bar + 1)/\(count)").monospacedDigit()
          }
        } else {
          Text("Groove").bold()
        }
        if performance.returningToGroove {
          Text("→ Groove · next beat").foregroundStyle(.orange)
        } else if let next = performance.queue.first {
          let grid = next.mode.onBeat ? "beat" : "bar"
          let suffix = performance.active == nil ? " · next " + grid : ""
          Text("→ \(next.mode.rawValue)\(suffix)").foregroundStyle(.orange)
        } else if let section = performance.active {
          Text(section.mode == .build ? "→ Drop" : "→ Groove").foregroundStyle(.secondary)
        } else {
          Text("1–5 next bar · 6 next beat").foregroundStyle(.secondary)
        }
      }
    }
  }
}

private struct CueStrip: View {
  let cues: [LiveCue]
  let edit: (QueueEdit) -> Void

  var body: some View {
    HStack(spacing: 12) {
      Label("QUEUE  \(cues.count)", systemImage: "list.number")
        .font(.caption.bold()).monospacedDigit().foregroundStyle(.secondary)
      Divider().frame(height: 18)
      if cues.isEmpty {
        Text("Click a pad or press 1–6 to add a section").foregroundStyle(.secondary)
        Spacer()
      } else {
        ScrollViewReader { reader in
          ScrollView(.horizontal) {
            LazyHStack(spacing: 6) {
              ForEach(Array(cues.enumerated()), id: \.element.id) { index, cue in
                item(cue, index: index)
                  .id(cue.id)
              }
            }
          }
          .onChange(of: cues) { old, new in
            if new.count > old.count, let last = new.last {
              reader.scrollTo(last.id, anchor: .trailing)
            } else if new.count < old.count, old.first != new.first, let first = new.first {
              reader.scrollTo(first.id, anchor: .leading)
            }
          }
        }
      }
      Button("Clear") { edit(.clear) }
        .disabled(cues.isEmpty)
        .help("Remove waiting sections and let the current section finish")
    }
    .padding(.horizontal, 12)
    .frame(height: 46)
    .background(Color.panel, in: RoundedRectangle(cornerRadius: 9))
  }

  private func item(_ cue: LiveCue, index: Int) -> some View {
    let length = cue.mode == .cut ? "1 beat" : cue.bars == 1 ? "1 bar" : "\(cue.bars) bars"
    let accent: Color = index == 0 ? .orange : .secondary
    return HStack(spacing: 5) {
      Text("\(index + 1)").font(.caption.monospaced().bold()).foregroundStyle(accent)
      Text(cue.mode.rawValue).fontWeight(.semibold)
      Text(length).foregroundStyle(.secondary)
      Button {
        edit(.move(cue.id, earlier: true))
      } label: {
        Image(systemName: "chevron.left").frame(width: 17, height: 24).contentShape(Rectangle())
      }.disabled(index == 0).help("Move earlier")
      Button {
        edit(.move(cue.id, earlier: false))
      } label: {
        Image(systemName: "chevron.right").frame(width: 17, height: 24).contentShape(Rectangle())
      }.disabled(index == cues.count - 1).help("Move later")
      Button {
        edit(.remove(cue.id))
      } label: {
        Image(systemName: "xmark.circle.fill").frame(width: 19, height: 24).contentShape(
          Rectangle())
      }.help("Remove \(cue.mode.rawValue) from queue")
    }
    .font(.callout)
    .buttonStyle(.plain)
    .padding(.horizontal, 8)
    .frame(height: 30)
    .background(accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 6))
  }
}
