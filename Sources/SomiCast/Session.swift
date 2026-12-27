import AppKit
import ScreenCaptureKit

struct Source: Identifiable {
    let id: SourceID
    let title: String
    let filter: SCContentFilter
    let size: CGSize
    let icon: NSImage?
    var region: CGRect? {
        if case .display(_, let rect) = id { return rect }
        return nil
    }

    func configuration(width: Int, fps: Int32, cursor: Bool, audio: Bool = false) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        let bounds = region?.size ?? size
        let scale = min(CGFloat(width) / max(1, bounds.width), CGFloat(width) * 9 / 16 / max(1, bounds.height))
        config.width = max(2, Int(bounds.width * scale / 2) * 2)
        config.height = max(2, Int(bounds.height * scale / 2) * 2)
        if let region { config.sourceRect = region }
        config.minimumFrameInterval = CMTime(value: 1, timescale: fps)
        config.showsCursor = cursor
        config.capturesAudio = audio
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48_000
        config.channelCount = 2
        config.queueDepth = 3
        config.preservesAspectRatio = true
        config.ignoreShadowsSingleWindow = true
        config.pixelFormat = kCVPixelFormatType_32BGRA
        return config
    }
}

@MainActor
final class Session: ObservableObject {
    enum State: String { case idle = "Ready", starting = "Starting", live = "Sharing", paused = "Paused", covered = "Stopped · TV covered" }
    @Published private(set) var state = State.idle
    @Published var message = ""
    @Published var sources: [Source] = []
    @Published private(set) var destinations = Displays.all.filter(\.eligible)
    @Published var selected: SourceID?
    @Published var target: UInt32? {
        didSet {
            guard oldValue != target else { return }
            shareAudio = false
            audioDevice = nil
        }
    }
    @Published var shareAudio = false
    @Published var audioDevice: String?
    @Published private(set) var audioOutputs = AudioOutput.available
    @Published var quality = Quality(rawValue: UserDefaults.standard.string(forKey: "quality") ?? "") ?? .balanced {
        didSet { UserDefaults.standard.set(quality.rawValue, forKey: "quality") }
    }
    @Published var cursor = !UserDefaults.standard.bool(forKey: "hideCursor") {
        didSet { UserDefaults.standard.set(!cursor, forKey: "hideCursor") }
    }
    @Published var fps60 = UserDefaults.standard.bool(forKey: "fps60") {
        didSet { UserDefaults.standard.set(fps60, forKey: "fps60") }
    }
    @Published var stats = ""
    @Published var activeTitle = ""
    @Published var pickerVersion = 0
    @Published var loading = false
    @Published var floating = UserDefaults.standard.bool(forKey: "floating") {
        didSet { UserDefaults.standard.set(floating, forKey: "floating"); statusChanged?() }
    }
    @Published var hotkeys = UserDefaults.standard.integer(forKey: "hotkeys") {
        didSet { UserDefaults.standard.set(hotkeys, forKey: "hotkeys"); shortcutsChanged?() }
    }
    var shortcutsChanged: (() -> Void)?
    var statusChanged: (() -> Void)?
    private var gate = FrameGate()
    private var output: ExtendedDisplayOutput?
    private var stream: SCStream?
    private var sink: CaptureSink?
    private var monitor: Task<Void, Never>?
    private var active: Source?
    private var refreshID = 0
    private var last = Date()
    private var shown = 0
    private var dropped = 0
    private var currentWidth = 0
    private var adjusting = false
    private var overloaded = 0
    private var stopTask: Task<Void, Never>?
    var chosen: Source? { sources.first { $0.id == selected } }
    var running: Bool { state == .live || state == .starting }
    var hasOutput: Bool { output != nil }
    var audioReady: Bool {
        !shareAudio || (audioDevice == nil && target == nil) || audioOutputs.contains { $0.id == audioDevice }
    }

    func refresh(request: Bool = false) async {
        guard CGPreflightScreenCaptureAccess() || (request && CGRequestScreenCaptureAccess()) else {
            message = SharingError.permission.rawValue
            return
        }
        refreshID += 1
        let ticket = refreshID
        loading = true
        defer { if refreshID == ticket { loading = false } }
        do {
            let list = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            guard ticket == refreshID else { return }
            let me = list.applications.filter { $0.processID == getpid() }
            let screens = Displays.all
            sources = list.windows.compactMap { window -> Source? in
                guard let app = window.owningApplication, app.processID != getpid(), window.windowLayer == 0,
                      window.frame.width >= 40, window.frame.height >= 40, !app.applicationName.isEmpty else { return nil }
                let name = window.title.flatMap { $0.isEmpty ? nil : $0 }
                return Source(id: .window(window.windowID, app.processID),
                    title: [app.applicationName, name].compactMap { $0 }.joined(separator: " — "),
                    filter: SCContentFilter(desktopIndependentWindow: window), size: window.frame.size,
                    icon: NSRunningApplication(processIdentifier: app.processID)?.icon)
            } + list.displays.map { screen in
                Source(id: .display(screen.displayID, nil),
                    title: screens.first { $0.id == screen.displayID }?.name ?? "Display \(screen.displayID)",
                    filter: SCContentFilter(display: screen, excludingApplications: me, exceptingWindows: []),
                    size: screen.frame.size, icon: nil)
            }
            pickerVersion += 1
            if chosen == nil { selected = nil }
            if state == .idle { message = sources.isEmpty ? "No sources available." : "" }
        } catch { message = error.localizedDescription }
    }

    func clearPicker() {
        refreshID += 1
        loading = false
        sources = []
        selected = nil
    }

    func start(_ source: Source) {
        guard source.id.safe(for: target), target == nil || Displays.screen(target!) != nil else {
            message = SharingError.destination.rawValue; return
        }
        refreshAudioOutputs()
        guard audioReady else {
            message = SharingError.audioDevice.rawValue
            return
        }
        invalidate()
        do {
            if output == nil {
                output = try ExtendedDisplayOutput(target: target)
                output?.onClose = { [weak self] in self?.closeOutput() }
            }
            guard output?.target == target else { throw SharingError.destination }
            active = source
            activeTitle = source.title
            message = ""
            state = .starting
            statusChanged?()
            let token = gate.begin()
            let audioEnabled = shareAudio
            let device = audioDevice
            output?.configureAudio(enabled: audioEnabled, device: device)
            let receiver = CaptureSink { [weak self] event, skipped in
                self?.receive(event, skipped: skipped, token: token)
            }
            currentWidth = quality.width
            let config = configuration(source)
            let capture = SCStream(filter: source.filter, configuration: config, delegate: receiver)
            try capture.addStreamOutput(receiver, type: .screen, sampleHandlerQueue: DispatchQueue(label: "SomiCast.frames", qos: .userInteractive))
            if audioEnabled {
                try capture.addStreamOutput(receiver, type: .audio, sampleHandlerQueue: DispatchQueue(label: "SomiCast.audio"))
            }
            sink = receiver
            stream = capture
            let stopping = stopTask
            monitor = Task { [weak self] in
                await stopping?.value
                guard self?.gate.accepts(token) == true else { return }
                do {
                    try await capture.startCapture()
                    guard self?.gate.accepts(token) == true else {
                        try? await capture.stopCapture(); return
                    }
                    while !Task.isCancelled {
                        try await Task.sleep(for: .milliseconds(500))
                        guard let self, self.gate.accepts(token) else { return }
                        if audioEnabled, let device, !AudioOutput.available.contains(where: { $0.id == device }) {
                            self.pause(SharingError.audioDevice.rawValue)
                            self.refreshAudioOutputs()
                            return
                        }
                        if case .window(let id, let pid) = source.id {
                            let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]]
                            guard let entry = list?.first, entry[kCGWindowOwnerPID as String] as? Int32 == pid,
                                  entry[kCGWindowIsOnscreen as String] as? Bool == true else {
                                self.pause(SharingError.source.rawValue); return
                            }
                        }
                        if self.state == .starting && Date().timeIntervalSince(self.last) > 8 {
                            self.pause("No frame received. Check the source and permissions."); return
                        }
                    }
                } catch {
                    if self?.gate.accepts(token) == true { self?.pause(error.localizedDescription) }
                }
            }
        } catch { pause(error.localizedDescription) }
    }

    private func configuration(_ source: Source) -> SCStreamConfiguration {
        source.configuration(width: currentWidth, fps: fps60 ? 60 : quality.fps, cursor: cursor, audio: shareAudio)
    }

    private func receive(_ event: CaptureSink.Event, skipped: Int, token: Int) {
        guard gate.accepts(token) else { return }
        switch event {
        case .unavailable(let reason): pause(reason)
        case .audio(let samples):
            guard state == .live else { return }
            do {
                for sample in samples { _ = try output?.play(sample) }
            } catch { pause("Audio playback failed. \(error.localizedDescription)") }
        case .frame(let sample):
            do {
                dropped += skipped
                if try output?.show(sample) == true {
                    shown += 1
                    if state == .starting { state = .live; statusChanged?() }
                } else { dropped += 1 }
                let elapsed = Date().timeIntervalSince(last)
                if elapsed >= 1 {
                    stats = "\(sample.imageBuffer.map { CVPixelBufferGetWidth($0) } ?? 0) px wide · \(Int(Double(shown)/elapsed)) fps · \(dropped) dropped"
                    overloaded = dropped > max(2, shown / 8) ? overloaded + 1 : 0
                    if overloaded >= 3, currentWidth > 1280, !adjusting, let stream, let active {
                        adjusting = true
                        let previous = currentWidth
                        currentWidth = currentWidth > 1920 ? 1920 : 1280
                        let config = configuration(active)
                        Task {
                            do { try await stream.updateConfiguration(config) }
                            catch { if gate.accepts(token) { currentWidth = previous } }
                            if gate.accepts(token) { adjusting = false }
                        }
                        overloaded = 0
                    }
                    shown = 0; dropped = 0; last = Date()
                }
            } catch { pause(error.localizedDescription) }
        }
    }

    private func invalidate() {
        gate.invalidate()
        output?.blank()
        monitor?.cancel()
        monitor = nil
        if let stream {
            let previous = stopTask
            stopTask = Task { await previous?.value; try? await stream.stopCapture() }
        }
        stream = nil
        sink = nil
        last = Date()
        stats = ""; shown = 0; dropped = 0; overloaded = 0; adjusting = false
    }

    func pause(_ reason: String = "") {
        invalidate()
        state = output == nil ? .idle : .paused
        message = reason
        statusChanged?()
    }

    func toggle() {
        if running { pause() }
        else if state == .paused, let active { start(active) }
    }

    func stop() {
        invalidate()
        active = nil
        activeTitle = ""
        shareAudio = false
        if output?.target != nil {
            state = .covered
            message = "Disconnect AirPlay before dismissing the cover to keep the desktop private."
            statusChanged?()
        } else { closeOutput() }
    }

    func closeOutput() {
        invalidate()
        active = nil
        activeTitle = ""
        shareAudio = false
        let old = output
        output = nil
        if old?.onClose != nil { old?.dismiss() }
        state = .idle
        message = ""
        statusChanged?()
    }

    func turnOffAudio() {
        shareAudio = false
        if running, let active { start(active) }
    }

    func refreshAudioOutputs() {
        audioOutputs = AudioOutput.available
    }

    func refreshDestinations() {
        destinations = Displays.all.filter(\.eligible)
        refreshAudioOutputs()
    }

    func displaysChanged() {
        refreshDestinations()
        clearPicker()
        if let target, Displays.screen(target) == nil {
            closeOutput()
            self.target = nil
            message = "Destination disconnected or no longer extended. Capture stopped."
        } else if hasOutput {
            stop()
            output?.refit()
            message = "Display layout changed. Verify the destination before restarting."
        }
    }
}
