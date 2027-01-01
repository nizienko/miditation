import AppKit
import Combine
import MusicEngine
import SwiftUI

@main struct MiditationApp: App {
  @State private var studio = Studio()
  var body: some Scene {
    Window("Miditation", id: "studio") {
      Workspace(s: studio).preferredColorScheme(.dark)
        .frame(minWidth: 1120, minHeight: 720)
        .onAppear {
          NSApp.setActivationPolicy(.regular)
          NSApp.activate(ignoringOtherApps: true)
          studio.scan()
        }
        .onDisappear { studio.stop() }
        .onReceive(
          NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
        ) { _ in studio.stop() }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
          studio.scan()
        }
    }.defaultSize(width: 1430, height: 940)
  }
}
struct Workspace: View {
  @Bindable var s: Studio
  var body: some View {
    VStack(spacing: 0) {
      header.padding(14)
      Divider()
      if s.perform {
        Perform(s: s)
      } else {
        HStack(spacing: 0) {
          Library(s: s, name: s.project.name).frame(width: 195)
          Divider()
          Patch(s: s)
          Divider()
          Inspector(s: s).frame(width: 268)
        }
      }
      Divider()
      Monitor(s: s).padding(12)
    }.background(Color.panel).tint(Color.mintSignal)
  }
  var header: some View {
    HStack(spacing: 14) {
      Label("miditation", systemImage: "waveform.path").font(.title2.bold())
      Button {
        if s.playing { s.stop() } else { s.play() }
      } label: {
        Label(s.playing ? "Stop" : "Play", systemImage: s.playing ? "stop.fill" : "play.fill")
      }.buttonStyle(.borderedProminent).foregroundStyle(.black)
      Stepper("\(Int(s.project.bpm)) BPM", value: $s.project.bpm, in: 30...300).fixedSize()
      Divider().frame(height: 24)
      Text(s.chordName).font(.title.bold()).foregroundStyle(Color.mintSignal)
      Text(keys[s.project.key] + " " + scales[s.project.mode])
      Position(s: s)
      Spacer()
      Button(s.perform ? "Patch" : "Perform") { s.perform.toggle() }
      Circle().fill(s.missing ? Color.red : Color.mintSignal).frame(width: 8, height: 8)
      Picker("MIDI", selection: $s.project.device) {
        ForEach(s.names.keys.sorted(), id: \.self) { d in Text(s.names[d] ?? "").tag(d) }
      }.frame(width: 200)
      Button("Panic") { s.stop(true) }.tint(.red).keyboardShortcut(".", modifiers: .command)
    }
  }
}

private struct Library: View {
  let s: Studio
  let name: String
  @State private var search = ""

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 10) {
        FileMenu(s: s)
        Text(name + (s.dirty ? " •" : "")).font(.headline)
        Text("PROJECTS").font(.caption).foregroundStyle(.secondary)
        ForEach(s.recent, id: \.self) { url in
          Button(url.deletingPathExtension().lastPathComponent) { s.open(url) }.buttonStyle(.plain)
        }
        ForEach(Project.styles.indices, id: \.self) { i in
          Button(Project.styles[i]) { s.replace(.demo(i)) }.buttonStyle(.plain)
        }
        Divider()
        TextField("Search blocks", text: $search).textFieldStyle(.roundedBorder)
        ForEach(Category.allCases, id: \.self) { category in
          Text(category.rawValue.uppercased()).font(.caption).foregroundStyle(.secondary).padding(
            .top, 8)
          ForEach(
            s.registry.kinds.filter {
              s.registry.category($0) == category
                && (search.isEmpty || $0.localizedCaseInsensitiveContains(search))
            }, id: \.self
          ) { k in
            Button {
              if category == .source {
                s.selected = s.project.nodes.first { $0.kind == k }?.id ?? 0
              } else {
                s.add(k)
              }
            } label: {
              Label(k, systemImage: category == .source ? "scope" : "plus.circle").frame(
                maxWidth: .infinity, alignment: .leading
              ).contentShape(Rectangle())
            }.buttonStyle(.plain)
          }
        }
      }.padding(14)
    }
  }
}

private struct Position: View {
  let s: Studio
  var body: some View { Text(position).monospacedDigit() }
  var position: String {
    let t = s.live.tick
    return String(
      format: "%03d · %02d · %02d", t / s.project.bar + 1, t % s.project.bar / s.project.beat + 1,
      t % s.project.beat)
  }
}

private struct Monitor: View {
  let s: Studio
  var body: some View {
    let live = s.live
    HStack(spacing: 18) {
      VStack(alignment: .leading) {
        Text(s.playing ? "●  RUNNING" : "○  STOPPED").foregroundStyle(Color.mintSignal)
        Text(s.warning.isEmpty ? "96 PPQ   /   MIDI 1.0" : s.warning).foregroundStyle(
          s.warning.isEmpty ? Color.gray : Color.orange)
      }.frame(width: 185, alignment: .leading)
      ForEach(0..<16, id: \.self) { i in
        VStack {
          Capsule().fill(
            s.playing && live.tick - live.last[i] < 26
              ? Color.mintSignal : Color.gray.opacity(0.24)
          ).frame(height: 5)
          Text("\(i+1)")
        }
      }
      Divider().frame(height: 40)
      VStack(alignment: .leading) {
        Text("MIDI MONITOR").foregroundStyle(.secondary)
        ForEach(live.log.prefix(3).indices, id: \.self) { i in Text(live.log[i]) }
      }.frame(width: 200, height: 63, alignment: .topLeading)
    }.font(.caption.monospaced())
  }
}
