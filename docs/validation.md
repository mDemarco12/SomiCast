# Validation record

## Checked on this host

- Debug and optimized Apple Silicon builds completed. Local codesign verification and Info.plist validation passed. The DMG checksum verified.
- Five standalone tests passed for secondary display eligibility, feedback prevention, stale callbacks, scaled reverse-drag clipping and preset caps. XCTest was unavailable in the installed Command Line Tools.
- Menu bar installation and local preview creation succeeded. A synthetic 320×180 sample was accepted by the renderer before and after layer removal. This verifies enqueue calls only.
- The updated preview accepted synthetic video and silent PCM audio through the shared render clock. After blanking, the output rejected the audio sample. This verifies local buffer handling.
- The launch probe reported one screen, zero eligible secondary displays and no capture permission. Live capture, real display placement, TV compatibility, audio routing, device latency and power remain unverified.

## Hardware acceptance procedure

Run with synthetic or non-sensitive windows. Record Mac model, macOS, receiver model and firmware, connection mode, display scale and network conditions. Repeat for a wired secondary monitor and each AirPlay receiver. Mark each result individually.

| Action | Acceptance criterion |
|---|---|
| Deny access, then enable and relaunch | Permission guidance, no capture until explicit Start |
| Click **Connect TV…**, pair in Displays, then return to SomiCast | Displays opens without requesting screen capture access. The TV appears in **Destination** once extended. No sharing starts until the user chooses a source and presses Start |
| Present an animated window and cover it with another app | Original window continues without the covering app |
| Resize, move, switch Spaces, minimize, close and quit source | No desktop fallback. Unavailable source clears or pauses. Inspect frame retention and recovery |
| Switch sources repeatedly while moving windows | Same receiver connection, no previous frames after switch |
| Pause, resume, then stop | Black on pause and stop. Resume restores selected source only |
| Share audio with a TV output selected, then pause, switch, and turn audio off | TV receives captured sound, old audio clears on transition, and native playback remains independent. Check lip sync on the receiver |
| Disconnect the selected audio output during a session | Captured playback stops and the app asks for an available output |
| Display and region share with moving pointer | Crop matches preview on Retina and non-Retina screens. SomiCast controls excluded |
| Mirror, unplug, sleep, lock, change primary display and reconnect | No automatic restart or redirected stream. Inspect for desktop exposure |
| Trigger notifications, Mission Control, workspace changes, app exit and crash | Document any visible unrelated content. Reject extended mode for confidential use on exposure |
| Try protected content and other browser tabs | Respect OS restrictions. No workaround or tab-isolation claim |
| Test keyboard-only use, VoiceOver, reduced motion/transparency, both appearances | Controls readable, reachable, named and operable |

Compare the same moving content with direct macOS window sharing and with macOS sharing only the local preview. Observe mirroring boundaries, connection time, privacy transitions and end-to-end latency.

## Performance protocol

Use a release build. Measure ten launches to status-item readiness, then five minutes idle and ten minutes per capture preset. Record Activity Monitor CPU, memory footprint and energy, and Instruments allocations, leaks, GPU usage and frame pacing when full Xcode is available. Track SomiCast and WindowServer separately. Check retained memory after 20 switches and start/stop cycles. Use a high-frame-rate camera filming source timecode and TV together to calculate median and p95 latency. Local enqueue counters cannot measure delivery.

Targets are under one second startup, under 1% idle CPU, under 50 MB idle and 250 MB active footprint, 1080p30 baseline and under 150 ms end-to-end where feasible. Evaluate 4K and 60 fps independently before combining. No benchmark results are asserted.
