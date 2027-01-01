# Korg electribe 2 Synth

The profile follows Korg's [electribe MIDI Implementation](https://www.korg.com/us/support/download/manual/0/367/2666/) on the [electribe downloads page](https://www.korg.com/us/support/download/product/0/367/). See the received channel and system real-time message tables and notes 6 and 7. The target is the blue Synth version. Hardware behavior still needs verification.

## Prepare a pattern

Start with low monitor volume and a spare empty pattern. Connect USB MIDI or a MIDI interface to MIDI IN and choose the matching destination in Miditation. Set the instrument's MIDI receive filter to Off for notes and CC. Start with outbound clock disabled. The demo supplies triggers, pitches and control changes. Select the sounds on the electribe.

| Part / channel | Suggested sound | Notes |
| --- | --- | --- |
| 1 | Kick | Drum trigger 60 |
| 2 | Clap | Drum trigger 60 |
| 3 | Closed hi-hat | Drum trigger 60 |
| 4 | Mono bass | Enable a filter for CC 74 |
| 5 | Pluck | Short envelope |
| 6 | Poly pad | Choose a poly voice assignment |
| 7 | Lead | Melody |
| 8–16 | Available | Add MIDI Output blocks |

The Instrument choice sets the drum articulation and label. It does not load a sample or oscillator. The supplied patches are arranged for individual electribe parts. General MIDI drum kits use different channel and note conventions.

## MIDI details

- Note On uses nonzero velocity. Explicit Note Off uses status 8n and release velocity 64. Retriggering a held key sends its release first. Some one-shot sounds may keep decaying after a release.
- The scheduler caps tracked voices at four per channel and 24 per destination, stealing the oldest when necessary. These are software ceilings. Oscillator cost, effects and release tails can reduce practical polyphony.
- CC 7 controls amp level, 10 pan, 71 resonance, 72 decay/release, 73 attack, 74 cutoff, 80 pitch, 81 glide, 82 oscillator edit, 83 filter EG intensity, 85 modulation depth, 86 modulation speed, 87 insert FX edit, 102 and 103 master FX X/Y. Values use raw seven-bit units. The Inspector allows custom controller numbers.
- CC rates are limited to 40 Hz per output. Unchanged values are suppressed. A per-device budget allows 2400 bytes/s plus a 192-byte burst. Each attack reserves its release. On overload the engine drops excess new events. Test dense patches before a performance.
- Program Change can select an entire pattern. The Program parameter sends a raw program number in the current bank. Bank selection is not automated. Keep Program at -1 until testing with a spare pattern.
- Clock is optional and goes to the main destination. For a clock test use the appropriate external clock mode on the instrument for USB or DIN. Start can launch its internal sequencer. An empty pattern prevents doubling the app's parts.
- Stop releases tracked keys and active hold pedals. Panic additionally clears hold pedals and sends All Notes Off and All Sound Off on 16 channels. A disconnected device cannot receive cleanup. Stop locally on the instrument if needed, reconnect, reselect the port and use Panic.

## Physical acceptance checklist

- [ ] Verify USB and DIN enumeration, unplug during a held chord and recovery after reconnect.
- [ ] Confirm part mapping, trigger pitch and velocity response on channels 1–7 and channel 16.
- [ ] Check note releases for one-shot, gated, mono and poly sounds. Exercise retriggers, mute, solo, Stop, Panic and app exit.
- [ ] Verify the named CCs, especially the channel 4 cutoff sweep. Check the receive filter and raw Program Change behavior on a spare pattern.
- [ ] Measure clock stability through tempo changes, Start and Stop. Verify 24 clock messages per quarter.
- [ ] Stress-test polyphony and MIDI bandwidth with long releases, dense arpeggios and concurrent LFOs.
