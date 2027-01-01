# miditation

A native macOS patch editor for generating MIDI in real time. The first instrument profile targets the blue Korg electribe 2 Synth. The app produces MIDI only. Listen through the connected instrument or route to a DAW with an IAC bus.

## Run on a Mac

Use macOS 14 or newer and Xcode 15 or newer with its command line tools. No third-party Swift packages are needed.

- From a successful GitHub Actions run, download **Miditation-macOS**, extract the artifact and open the enclosed **Miditation-macOS.zip**. The app is a universal, ad-hoc signed test build. It has no Developer ID signature or Apple notarization. Gatekeeper may require approval in System Settings → Privacy & Security. Only approve builds you trust.
- From source, run `bash "Build Miditation.command"` in the project directory. This runs the tests, packages both architectures and reveals **dist/Miditation.app** in Finder. For development, open Package.swift in Xcode and choose the Miditation scheme, or run `swift run Miditation`.

## First patch

1. Start with **Progressive Trance** and **Virtual Receiver**. Press **Play**. Watch the MIDI monitor and switch to **Perform**. The receiver records events inside the app and makes no sound.
2. Select **Harmony**. Choose a key and mode. Each chord is a scale degree, so changing the key transposes the progression. In progression mode set a length in meter beats, add chords or reorder them with the arrows. Static mode uses the first chord. Select **Clock** to change meter, swing, seed and optional outbound transport.
3. Drag a block header to move it. Assign the same positive move group to several blocks to move them together. Drag the background to pan. Use the zoom slider and Fit. Drag from a port or its label to any highlighted block. Start at either end. Two clicks also work. A dashed orange cable indicates a pending replacement. Press Escape or drop on empty space to cancel. Right-click a port to connect by name or remove a cable. Option-click an input to disconnect it directly. The Inspector also lists removable cables. A MIDI port at the far right represents the physical or virtual destination.
4. To build a patch from **Project → New**, add Bass and MIDI Output. Wire Clock → Bass, Harmony → Bass and Bass notes → MIDI Output. Attach Euclidean Rhythm to Clock and wire its rhythm to Bass to override the built-in pattern. The optional Transpose processor goes between notes and output.
5. Link a parameter to a global macro from its **Link** menu. An attached LFO takes priority for the selected target. The LFO rate is cycles per quarter note when synced and Hz otherwise. Program -1 disables program changes. The main device can be overridden on individual outputs.
6. **Perform** shows the last 16 sixteenth-note steps per channel. Gain scales note velocity. Energy changes dynamics, Tension biases scale tones against chord tones, Complexity controls melodic leaps, Variation changes motif and pattern deviations, and Density changes bass and melody occupancy. Mute wins over Solo.
7. Save before quitting. **Project** supports New, Open, Save, Duplicate and MIDI export. Duplicate saves a separate JSON file and switches to that copy. The MIDI file starts at tick zero using the current settings and seed. It stores a conductor track and 16 channel tracks. Multiple destinations on the same channel are merged in the file. Live parameter gestures are not recorded.

## Verification

Run the following on macOS or Linux with Swift 5.9+ and Python 3.

```sh
swift build
swift test
swift run -c release Render
python3 scripts/check_midi.py
```

On Linux the package builds MusicEngine, Render and tests. The SwiftUI executable and Core MIDI adapter require the Apple SDK. Render writes four JSON patches and 16-bar MIDI files to dist/Demos. The independent Python reader verifies track sizes, timing, note pairing and channel routing.

See [hardware setup and acceptance](docs/Electribe.md), [architecture](docs/Architecture.md) and [implementation plan](docs/superpowers/plans/2027-01-01-miditation.md).
