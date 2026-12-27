# SomiCast feasibility

The initial host is an M4 Pro running macOS 26.6.2 with the macOS 15.2 SDK, Swift 6.0.3 and Rust 1.97.1. The deployment target is macOS 14 for SCScreenshotManager, aspect-preserving stream configuration and AVSampleBufferVideoRenderer. The Apple Silicon build uses Command Line Tools.

## Language decision

Swift can pass ScreenCaptureKit sample buffers to AVFoundation without app-side pixel conversion. SwiftUI, AppKit, Core Graphics and the native capture APIs provide the control plane. Rust could own a future portable transport or CPU-heavy algorithm. Today it would add a build toolchain, cross-language cancellation, buffer lifetime and synchronization work while the same system components would do capture, composition and AirPlay encoding. There is no comparative speed or memory measurement. Revisit after profiling identifies a bottleneck and compare identical workloads including bridge overhead.

## Receiver decision

[Apple's Tahoe guide](https://support.apple.com/guide/mac-help/stream-video-and-audio-with-airplay-mchld7e543a0/26/mac/26) describes Control Center window sharing and extension. Try direct system window sharing first as a baseline, especially when desktop exposure would be unacceptable. SomiCast targets persistent presentation with app-controlled switching, blanking and scaling. A second experiment is to share only SomiCast's local preview through the system window chooser where supported.

[AVRoutePickerView](https://developer.apple.com/documentation/avkit/avroutepickerview) routes media playback. No documented public API was identified for forcing an extended AirPlay desktop or routing arbitrary SCStream buffers directly to a TV. macOS handles receiver discovery, pairing, transport, network choice, codecs and buffering. A connected NSScreen is a display, not proof of an AirPlay receiver or its identity. Bonjour discovery alone cannot establish this session. SomiCast opens no network sockets. It cannot enforce a specific LAN path or audit the system route.

A future authenticated, encrypted WebRTC receiver could isolate output from the desktop and expose transport statistics. It would require signaling, pairing, codec negotiation and a browser or installed receiver. TV browser capabilities and latency need device tests. Avoid adding this dependency to the native path.

## Privacy boundary

[Single-window filters](https://developer.apple.com/videos/play/wwdc2022/10155/) capture covered content. Minimization can suspend frames. A static window can also stop producing new frames. Never use frame silence alone as proof of minimization. Protected surfaces may appear black. A browser window can change tabs, and its entire visible content is shared. Use a dedicated browser window. Audio capture can include other windows from the same application. System output can independently switch to the TV. Check Sound settings before connecting.

An extended desktop is visible before cover, after dismissal or crash, and potentially during Spaces changes, system overlays and display rearrangement. A borderless window cannot guarantee exclusive ownership. Display capture includes unrelated content in the selected area. Use only a clean destination and test with harmless data first.

## Implementation

The SwiftUI picker requests Screen Recording permission on demand for a custom thumbnail grid and region selection. [Apple recommends the system picker](https://developer.apple.com/documentation/screencapturekit/sccontentsharingpicker) for user-scoped capture. The custom picker trades that narrower grant for preselection thumbnails and a crop preview. Opening the picker again can generate new thumbnails while permission is granted. The active stream uses a separate explicit selection.

Session owns the lifecycle on the main actor. Each capture uses an independent SCStream with a three-buffer capture queue. A locked slot holds at most one pending output event for main-thread rendering. Generation checks reject late callbacks during stop, pause and switch. A switch replaces the stream while preserving the presentation window. A suspended or invalid frame blanks output. A 500 ms window-presence check complements stream errors while sharing, conservatively pausing off-Space windows. It does not run when idle.

ExtendedDisplayOutput places an opaque borderless NSWindow over the chosen screen and uses AVSampleBufferDisplayLayer with aspect fit. Pause removes the video layer and flushes its renderer. Stop preserves an external black cover. An invalid destination ends the session. Changes to display geometry stop sharing and require user action. No session resumes automatically.

Quality presets bound capture dimensions at 1280×720, 1920×1080 or 3840×2160. Fast mode requests up to 60 fps at 720p. The optional 60 fps setting also applies to other presets. Local overload across three reporting intervals lowers the capture cap. Restarting or resuming resets it. Frame counts represent samples accepted locally, not TV refreshes or AirPlay delivery. There is no app-managed bitrate, encoding, recording, persistent frame cache or custom transport.

A future transport should implement PresentationOutput and move destination-specific lifecycle operations out of Session. Keep authenticated receiver pairing separate from OS display selection. Never infer trust from the display name or reconnect to a different screen automatically.

## Audio sharing

Audio starts off for each session. When enabled, the same ScreenCaptureKit stream provides 48 kHz stereo audio and video. The capture excludes SomiCast’s own playback. An AVFoundation synchronizer plays both streams against a shared clock with a short buffer for audio. Pause, stop, and source changes mute and clear captured audio. The renderer uses the explicitly selected Core Audio output for external presentations. A receiver must appear to macOS as an audio output. AirPlay video and audio transport latency still depend on macOS and the receiver.
