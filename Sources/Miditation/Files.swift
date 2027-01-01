import MusicEngine
import SwiftUI
import UniformTypeIdentifiers

extension Studio {
  func mayReplace() -> Bool {
    if dirty {
      let alert = NSAlert()
      alert.messageText = "Save changes to " + project.name + "?"
      alert.addButton(withTitle: "Save")
      alert.addButton(withTitle: "Cancel")
      alert.addButton(withTitle: "Discard")
      switch alert.runModal() {
      case .alertFirstButtonReturn: return save()
      case .alertSecondButtonReturn: return false
      default: break
      }
    }
    return true
  }
  func replace(_ p: Project) {
    if mayReplace() { load(p) }
  }
  func open(_ url: URL) {
    guard mayReplace() else { return }
    do {
      let p = try Project.open(Data(contentsOf: url))
      load(p, url: url)
      remember(url)
    } catch { warning = error.localizedDescription }
  }
  func remember(_ url: URL) {
    recent = Array(([url] + recent.filter { $0 != url }).prefix(6))
    UserDefaults.standard.set(recent.map(\.path), forKey: "recent")
  }
  func browse() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json]
    if panel.runModal() == .OK, let url = panel.url { open(url) }
  }
  @discardableResult func save(asCopy: Bool = false) -> Bool {
    var target = asCopy ? nil : file
    if target == nil {
      let panel = NSSavePanel()
      panel.allowedContentTypes = [.json]
      panel.nameFieldStringValue = project.name + (asCopy ? " Copy" : "") + ".json"
      guard panel.runModal() == .OK else { return false }
      target = panel.url
    }
    guard let url = target else { return false }
    do {
      var copy = project
      copy.name = url.deletingPathExtension().lastPathComponent
      try copy.json().write(to: url, options: .atomic)
      project = copy
      file = url
      dirty = false
      remember(url)
      warning = ""
      return true
    } catch {
      warning = error.localizedDescription
      return false
    }
  }
  func exportMIDI() {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = project.name + ".mid"
    panel.allowedContentTypes = [UTType(filenameExtension: "mid") ?? .data]
    guard panel.runModal() == .OK, let url = panel.url else { return }
    let snapshot = project
    let bars = exportBars
    warning = "Rendering MIDI…"
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        try snapshot.midi(bars: bars).write(to: url, options: .atomic)
        DispatchQueue.main.async { self.warning = "Saved " + url.lastPathComponent }
      } catch { DispatchQueue.main.async { self.warning = error.localizedDescription } }
    }
  }
}
struct FileMenu: View {
  @ObservedObject var s: Studio
  var body: some View {
    Menu("Project") {
      Button("New") { s.replace(Project()) }.keyboardShortcut("n")
      Button("Open…") { s.browse() }.keyboardShortcut("o")
      Button("Save") { s.save() }.keyboardShortcut("s")
      Button("Duplicate…") { s.save(asCopy: true) }.keyboardShortcut("d")
      Divider()
      Picker("Export length", selection: $s.exportBars) {
        ForEach([1, 2, 4, 8, 16, 32, 64, 128, 256], id: \.self) { bars in
          Text("\(bars) bars").tag(bars)
        }
      }
      Button("Export MIDI…") { s.exportMIDI() }.keyboardShortcut("e")
    }
  }
}
