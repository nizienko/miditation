<img src="Assets/Miditation.png?v=2" width="112" alt="Miditation’s pink patch cable icon">

# miditation

A native macOS patch editor for generating MIDI in real time. The first instrument profile targets the blue Korg electribe 2 Synth. The app produces MIDI only. Listen through the connected instrument or route to a DAW with an IAC bus.

## Platform support

| Platform | What you can run |
| --- | --- |
| macOS 14+ (Apple Silicon and Intel) | Full editor, live Core MIDI output and offline MIDI export. One universal app covers both architectures. |
| Linux | MusicEngine, PatchKit and the Render command-line tool for offline demo export. No graphical editor or live MIDI output. |

GitHub Actions tests the Swift package and checks exported MIDI files on macOS and Ubuntu. Only the macOS workflow packages a desktop app. Windows is untested.

## Run on a Mac

To build from source, install Xcode 15 or newer with its command line tools. No third-party Swift packages are needed.

- Download [Miditation-macOS.zip](https://github.com/nizienko/miditation/releases/latest/download/Miditation-macOS.zip) from the [latest release](https://github.com/nizienko/miditation/releases/latest), unzip it and open Miditation.app. The app is a universal, ad-hoc signed test build. It has no Developer ID signature or Apple notarization. Gatekeeper may require approval in System Settings → Privacy & Security. Only approve builds you trust.
- From source, run `bash "Build Miditation.command"` in the project directory. This runs the tests, packages both architectures and reveals **dist/Miditation.app** in Finder. For development, open Package.swift in Xcode and choose the Miditation scheme, or run `swift run Miditation`.

## First patch

Use the power button at the left of any block header or the switch in the Inspector to turn a block on or off. While playing, an orange clock shows the requested state until the first tick of the next bar. Click again before then to cancel. While stopped, changes apply immediately. Disabled blocks keep their cables but emit no signals. Switching off Clock silences its patch outputs while the transport keeps counting bars. Saving and MIDI export use the requested settings.

1. Start with **Progressive Trance** and **Virtual Receiver**. Press **Play**. Watch the MIDI monitor and switch to **Perform**. The receiver records events inside the app and makes no sound.
2. Select **Harmony**. New projects and Progressive Trance start with eight chords. Pick a root on the left and a chord on the right. **Auto** builds a triad or seventh from the scale. Other choices keep their intervals when you change the mode. Orange notes indicate that the chord includes a pitch outside the scale. Changing the key transposes the progression. Set lengths in meter beats, reorder with the arrows, or use **+1** and **+4** to append one chord or a four-chord phrase. Static mode uses the first chord. Select **Clock** to change meter, swing, seed and optional outbound transport.
3. Drag a block header to move it. Assign the same positive move group to several blocks to move them together. Drag the background to pan. Use the zoom slider and Fit. Drag from a port or its label to any highlighted block. Start at either end. Two clicks also work. A dashed orange cable indicates a pending replacement. Press Escape or drop on empty space to cancel. Right-click a port to connect by name or remove a cable. Option-click an input to disconnect it directly. The Inspector also lists removable cables. A MIDI port at the far right represents the physical or virtual destination.
4. To build a patch from **Project → New**, add Bass and MIDI Output. Wire Clock → Bass, Harmony → Bass and Bass notes → MIDI Output. Attach Euclidean Rhythm to Clock and wire its rhythm to Bass to override the built-in pattern. The optional Transpose processor goes between notes and output.
5. Link a parameter to a global macro from its **Link** menu. An attached LFO takes priority for the selected target. The LFO rate is cycles per quarter note when synced and Hz otherwise. Program -1 disables program changes. The main device can be overridden on individual outputs.
6. **Perform** shows the last 16 sixteenth-note steps per channel. Gain scales note velocity. At **Tension 0** (the default), Melody uses only notes from the current chord. Raise Tension to allow other scale notes inside the motif. Saved patches keep their Tension setting. Energy changes dynamics, Complexity controls melodic leaps, Variation changes motif and pattern deviations, and Density changes bass and melody occupancy. Mute wins over Solo.
7. Save before quitting. **Project** supports New, Open, Save, Duplicate and MIDI export. Duplicate saves a separate JSON file and switches to that copy. The MIDI file starts at tick zero using the current settings and seed. It stores a conductor track and 16 channel tracks. Multiple destinations on the same channel are merged in the file. Live parameter gestures are not recorded.

## Patterns and algorithms

Try **Pocket Garage** for a syncopated chord walk and a call-and-response melody, **Clave House** for a clave against a triplet arpeggio, or **Drifting Glass** for a changing 13-step rhythm. [Практическое руководство по генераторам](docs/Generators.ru.md)

| Block | Inspector controls |
| --- | --- |
| Drum | Choose one of 19 patterns and rotate it by up to 15 sixteenths. |
| Bass | Combine 12 rhythms with Root, Root / fifth, Octave bounce, Chord walk or Approach. |
| Euclidean Rhythm | Algorithm also offers Burst, Twin bursts, Scatter and Metric. Refresh changes the last two after 1, 2, 4 or 8 cycles. |
| Arpeggiator | Direction includes Outside in, Inside out, Low pedal, High pedal and Shuffle. |
| Melody | Choose Scale walk, Arch, Call & response, Pendulum or Markov. Both Melody and Arpeggiator support straight, triplet and dotted rates. |
| Pad | Voicing includes Second inversion, Drop 2 and Wide. |

When stopped, Drum and Bass preview the base rhythm before probability, fills and variations. A connected rhythm overrides it. Older patches retain the previous macro and LFO ranges on expanded menus. Clear both assignments on the parameter and reconnect to sweep the full menu.

## Live performance

Open **Perform** and click pads or press **1–6** to append sections before Play or while playing. Repeated presses add separate entries. **Section bars** selects 1, 2, 4 or 8 bars for keys 2–5. Each entry keeps its own length. The mint pad is playing and orange marks the next entry.

**Cohesion** in Perform controls the real-time Conductor. At 0% the original live patterns play independently. At 100% simultaneous arpeggiator attacks trade places in Interlude, Breakdown and Build, with room for distinct chord tones on Build downbeats. A single arpeggiator trades with Melody during Interlude. Intermediate values keep some of the layering, repeatably for the same seed. Above 0%, live sections also align swing to the bar and retain Pad voice leading across rests. Groove changes only for patches with explicit Conductor interactions. New projects start at 50%, older projects at 0%. Save the patch to keep the value.

### Progressive Trance — Ensemble

Choose **Progressive Trance — Ensemble** in Projects, route channels 1–7 to instruments, press Play and sweep **Perform → Cohesion** from 0% to 100% in Groove. Solo channels 1 and 4 together to hear the bass move from eighths to offbeats. Solo 5 and 7 together to hear the arpeggiator answer the melody. The Virtual Receiver is silent.

In a note generator’s **Inspector → Conductor**, choose one other generator under **Listen to**. Select **None** to clear the rule. **Amount × Cohesion** sets its strength.

- **Avoid** skips attacks that coincide with the source after swing.
- **Complement** also leaves the first half of a meter beat after each source attack free, then boosts existing notes in the second half by up to 25% velocity. After one beat the part returns to normal. The rule respects rests and never invents triggers.

Rules run in Groove, live sections and normal MIDI exports. Multiple MIDI outputs of a generator share one decision. Only audible sources count, so include the source when soloing. The seed and tick make intermediate settings repeatable.

The **Queue** runs from left to right. Use the arrows to reorder entries, × to remove one or **Clear** to empty the waiting list while the current section finishes. Scroll horizontally for longer queues. A prepared sequence starts on Play. During playback each entry waits for the current section to finish and its own launch grid. After a Cut, the normal groove plays until the next bar if a full-bar section follows.

| Key | Pad | Starts | What happens |
| --- | --- | --- | --- |
| 1 | Fill | Next bar | One bar with extra drum hits and accents in the second half |
| 2 | Interlude | Next bar | Melody and alternating arpeggiators trade the lead over a lighter rhythm |
| 3 | Breakdown | Next bar | Drums and bass fall away, arpeggios slow down |
| 4 | Build | Next bar | Bass drops out, rolls and arpeggios accelerate, a short rest leads into the next cue or a one-bar Drop if the queue is empty |
| 5 | Drop | Next bar | Kick on meter beats, bass and velocity accents on the downbeat |
| 6 | Cut | Next beat | Release notes and pedals for one meter beat while the clock runs |
| 0 | Groove | Next beat | Clear the queue and return to normal generation |

**Auto Fill** schedules Fill on every 4th, 8th or 16th bar when free. It starts off. The Drum block's existing Fill Probability still works independently. Mute, Solo, node power, external rhythms and probability gates remain in force. Gestures use the parts in your patch. Stop clears the queue and Auto Fill. A meter edit ends the running section. Live cues stay out of project files and normal MIDI exports.

[Практика, примеры и музыкальная теория](docs/LivePerformance.ru.md)

## Start octave

Select a note generator and use **Start Octave** in the Inspector. Each step shifts the part by 12 semitones. The range is C0–C6, with C4 at MIDI note 60. The setting supports macro links and LFO modulation.

| Generator | Default | What moves |
| --- | --- | --- |
| Drum | C4 | Trigger note for the selected part |
| Bass | C2 | Root register before Octave Variation |
| Arpeggiator | C3 | Chord register before the Octaves span |
| Pad | C3 | Whole voicing, including the existing Octave Shift |
| Melody | C4 | Lower bound of the Range window |

Arpeggiator and Pad use the selected octave as the base for the key and scale degrees. At the MIDI limits, Arpeggiator cycles through the available notes and Pad shifts the chord together to keep all voices playable. Existing patches retain their original register. Euclidean Rhythm supplies timing and velocity only.

## Verification

Run the following on macOS or Linux with Swift 5.9+ and Python 3.

```sh
swift build
swift test
swift run -c release Render
python3 scripts/check_midi.py
```

Render writes eight JSON patches and 16-bar MIDI files to dist/Demos. The Ensemble demo defaults to 50% Cohesion. Compare the same performance at 0% and 100% in `dist/Demos/Ensemble`. The independent Python reader verifies track sizes, timing, note pairing and channel routing.

See [hardware setup and acceptance](docs/Electribe.md), [architecture](docs/Architecture.md) and [implementation plan](docs/superpowers/plans/2027-01-01-miditation.md).

## Releases

Pushing a tag like `v0.1` or `v0.1.1` publishes the universal macOS app, demo patches with MIDI exports and SHA-256 checksums after both CI jobs pass.

## License

[MIT](LICENSE)
