# Miditation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a playable, reproducible macOS patch editor for external MIDI instruments, starting with the blue Korg electribe.

**Architecture:** MusicEngine owns value-type project snapshots, typed acyclic routing, clock, harmony, per-node state and a scheduler. A serial worker advances integer ticks and delivers bytes to a transport. SwiftUI edits snapshots and renders sampled telemetry. Offline rendering advances the same engine without wall time.

**Tech Stack:** SwiftPM, Foundation, XCTest, SwiftUI Canvas, Core MIDI, JSON and GitHub Actions.

For each stage add regression cases under Tests/MusicEngineTests, run swift build and swift test, parse the Mac sources on Linux and commit. Require a separate macOS build and physical acceptance pass.

- [x] 1. In Sources/MusicEngine implement Project, Registry, Engine and Scheduler. Check meter, chord looping, port types, cycle rejection, retriggers and Stop. Start with a virtual sink.
- [x] 2. Add Generators and Presets. Check Euclidean counts, chord following and repeatable seven-channel Progressive Trance output.
- [x] 3. In Sources/Miditation add the serial player, Core MIDI adapter and SwiftUI patch editor. Check live edits and invalid graph handling. On Mac verify dragging, wiring and hot unplug.
- [ ] 4. Add LFO, bounded CC output and performance controls. Compare seeded runs under each macro and verify mute releases.
- [ ] 5. Add Storage, format-1 MIDI, three more presets, app packaging and CI. Round-trip JSON, reject malformed data and examine track lengths. Document the Korg setup and remaining hardware checks.

Keep input, scene sequencing, scripting, AI, simulations, audio recording and embedded hardware outside this release. Future sources can emit typed values through registry entries and future hosts can consume the scheduler's messages.
