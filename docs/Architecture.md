# Architecture and verification

## Boundaries

MusicEngine is a SwiftPM target that imports Foundation. Project is a versioned value snapshot with a seed, meter, diatonic progression, mixer, node parameters, positions, MIDI destinations and edges. Transient state belongs to Engine. Opening a project validates it before use. Play starts from tick zero. An edit replaces the graph on a serial queue and preserves the transport position.

Registry stores each block's category, input and output types, parameter descriptions and render closure. Registry.compile validates ranges and unique inputs, rejects cycles and orders producers before consumers. An input accepts one producer and an output may fan out. The Clock and Harmony sources are unique. There is a 256-block limit. A counter-based random function combines the project seed, node ID, optional local seed, time index and stream. Changing node order does not change the random stream for a given node.

To add a generator, implement a mutating registration method in an extension of Registry inside MusicEngine. Register a stable string key, a Block with typed ports, parameters and a closure taking Frame and inout Memory. Call the registration method from Registry.init. Return typed signals keyed by declared output port. Cover deterministic replay and missing connections in XCTest. The library and Inspector derive their controls from the registry. This extension point is for Swift developers. Runtime scripts are outside this version.

Clock resolution is 96 ticks per quarter. Player wakes on a serial dispatch queue, checks monotonic time and advances absolute deadlines. A stall over 100 ms stops playback. No audio thread or incoming MIDI clock is involved. Scheduler queues swung triggers, releases due keys and caps polyphony. Core MIDI sends immediately on that queue. This is a soft real-time design. Timing under macOS load still needs measurement.

The macOS host scans destinations by unique ID, keeps a virtual receiver at ID zero and samples telemetry for SwiftUI. The portable Render tool and the app's MIDI exporter both run Engine without a timer. Future embedded hosts can use Engine.next and Engine.stop directly.

## Conductor interactions

A note generator can store one optional `interaction` with a source generator ID, mode and amount. Connections between blocks still form an acyclic signal graph. The Conductor separately compiles listener relationships and maps audible MIDI outputs back to generators. It visits upstream rules first, using sorted IDs for deterministic traversal. In a cycle a voice that has already displaced another simultaneous attack is protected for that tick.

The original live-section arbitration runs before MIDI budgeting. The scheduler then combines delayed and immediate messages due on this tick. Ensemble rules process those attacks together, before voice allocation or retriggering. A discarded attack uses its existing budget reservation but cannot cut a held note. All notes and output branches of one voice share the same threshold on a given tick. CC, program changes and releases pass through unchanged.

`EnsembleMemory` records the last emitted onset of each audible source, even at zero Cohesion. Complement measures its response window in meter beats. Editing unrelated blocks keeps the history, losing the source's last audible route removes it, and Cut and Stop clear it. A patch with no interactions keeps the original Groove and export behavior.

## Development record

| Stage | Linux build and XCTest | Outstanding acceptance |
| --- | --- | --- |
| Clock, graph, scheduling | 4 passed | Physical timing |
| Musical generators | 6 passed | Instrument voicing |
| Patch editor and live player | 8 passed | Native UI compilation and interaction |
| Modulation and performance | 11 passed | Hardware CC response |
| Storage, export and packaging | 13 passed | macOS packaging and download |
| Stability and routing review | 21 passed | Physical checklist and macOS smoke test |

On macOS, build the package and launch the app. Test the virtual receiver first. Drag, group and reconnect nodes, edit the progression during playback, check all five macros and mute a held pad. Save, duplicate, reopen and export. Verify Stop, Panic and Quit before running the [hardware checklist](Electribe.md). The workflow in .github/workflows/macos.yml runs the build, test suite, universal packaging and MIDI file verification on pushes, pull requests and manual dispatch.
