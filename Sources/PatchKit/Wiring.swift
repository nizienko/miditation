import Foundation
import MusicEngine

package enum Side { case input, output }
package struct Jack: Hashable {
  package let node: Int
  package let port: MusicEngine.Port
  package let side: Side
  package init(_ node: Int, _ port: MusicEngine.Port, _ side: Side) {
    self.node = node
    self.port = port
    self.side = side
  }

  package func touches(_ e: MusicEngine.Edge) -> Bool {
    e.port == port && (side == .input ? e.to : e.from) == node
  }
}

/// One drag or two clicks. An occupied inlet stays connected throughout the preview.
package struct Cable {
  package let origin: Jack
  package let targets: [Jack]
  package init(_ origin: Jack, _ project: Project, _ registry: Registry) {
    self.origin = origin
    let forward = origin.side == .output
    // A legal new edge must not close a path already in the graph.
    var excluded: Set<Int> = [origin.node]
    var stack = [origin.node]
    while let id = stack.popLast() {
      for edge in project.edges where (forward ? edge.to : edge.from) == id {
        let next = forward ? edge.from : edge.to
        if excluded.insert(next).inserted { stack.append(next) }
      }
    }
    targets = project.nodes.compactMap { n in
      guard !excluded.contains(n.id) else { return nil }
      let available = forward ? registry.inputs(n.kind) : registry.outputs(n.kind)
      guard available.contains(origin.port) else { return nil }
      return Jack(n.id, origin.port, forward ? .input : .output)
    }
  }

  package func edge(to target: Jack) -> MusicEngine.Edge {
    origin.side == .output
      ? MusicEngine.Edge(origin.node, origin.port, target.node)
      : MusicEngine.Edge(target.node, origin.port, origin.node)
  }

  package func replacing(_ target: Jack, in project: Project) -> MusicEngine.Edge? {
    let edge = edge(to: target)
    return project.edges.first { $0.to == edge.to && $0.port == edge.port && $0 != edge }
  }

  package func connect(_ target: Jack, in project: Project, _ registry: Registry) throws -> Project
  {
    guard targets.contains(target) else { throw PatchError.invalid("Choose a highlighted block.") }
    var result = project
    let new = edge(to: target)
    if project.edges.contains(new) { return project }
    if let old = replacing(target, in: project), let index = result.edges.firstIndex(of: old) {
      result.edges[index] = new
    } else {
      result.edges.append(new)
    }
    _ = try Engine(result, registry: registry)
    return result
  }
}
