import AppKit
import AVFoundation
import ScreenCaptureKit

@MainActor
enum Displays {
    static func id(_ screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    static var all: [Destination] {
        NSScreen.screens.map {
            let number = id($0)
            return Destination(id: number, name: $0.localizedName, primary: number == CGMainDisplayID(),
                mirrored: CGDisplayIsInMirrorSet(number) != 0 || CGDisplayIsInHWMirrorSet(number) != 0,
                active: CGDisplayIsActive(number) != 0)
        }
    }

    static func screen(_ number: UInt32) -> NSScreen? {
        guard all.contains(where: { $0.id == number && $0.eligible }) else { return nil }
        return NSScreen.screens.first { id($0) == number }
    }
}

@MainActor
protocol PresentationOutput: AnyObject {
    func blank()
    func show(_ buffer: CMSampleBuffer) throws -> Bool
    func dismiss()
}

enum SharingError: String, LocalizedError {
    case destination = "Select an active extended display. Mirrored and primary displays cannot be destinations."
    case source = "Source unavailable. Restore the window or select another source."
    case render = "The video renderer failed. Stop and try again."
    case audio = "The audio renderer failed."
    case audioDevice = "Choose an available audio output or turn off Share audio."
    case permission = "Allow Screen Recording in System Settings → Privacy & Security. Reopen SomiCast if required."
    var errorDescription: String? { rawValue }
}

@MainActor
final class ExtendedDisplayOutput: NSObject, PresentationOutput, NSWindowDelegate {
    let target: UInt32?
    private let window: NSWindow
    private let surface = NSView()
    private var layer: AVSampleBufferDisplayLayer?
    private var audioEnabled = false
    private var audioDevice: String?
    private var audio: SynchronizedAudio?
    var onClose: (() -> Void)?

    init(target: UInt32?) throws {
        self.target = target
        let frame: CGRect
        if let target {
            guard let screen = Displays.screen(target) else { throw SharingError.destination }
            frame = screen.frame
        } else {
            frame = CGRect(x: 0, y: 0, width: 768, height: 432)
        }

        window = NSWindow(contentRect: frame, styleMask: target == nil ? [.titled, .closable, .resizable] : .borderless,
                          backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.backgroundColor = .black
        window.isOpaque = true
        window.title = "SomiCast Preview"
        surface.wantsLayer = true
        surface.layer?.backgroundColor = NSColor.black.cgColor
        window.contentView = surface
        if target != nil {
            window.hasShadow = false
            window.level = .popUpMenu
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.setFrame(frame, display: true)
        } else {
            window.center()
        }
        window.orderFrontRegardless()
    }

    func refit() {
        if let target, let screen = Displays.screen(target) {
            window.setFrame(screen.frame, display: true)
        }
    }

    func windowWillClose(_ notification: Notification) { let callback = onClose; onClose = nil; callback?() }

    func configureAudio(enabled: Bool, device: String?) {
        audioEnabled = enabled
        audioDevice = device
    }

    func play(_ buffer: CMSampleBuffer) throws -> Bool {
        try audio?.enqueue(buffer) ?? false
    }

    func blank() {
        audio?.stop()
        audio = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.removeFromSuperlayer()
        layer?.sampleBufferRenderer.flush()
        layer = nil
        CATransaction.commit()
    }

    func show(_ buffer: CMSampleBuffer) throws -> Bool {
        if let target, window.screen.map(Displays.id) != target { throw SharingError.destination }
        if layer == nil {
            let video = AVSampleBufferDisplayLayer()
            video.frame = surface.bounds
            video.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            video.videoGravity = .resizeAspect
            surface.layer?.addSublayer(video)
            if audioEnabled {
                audio = SynchronizedAudio(device: audioDevice, video: video.sampleBufferRenderer)
            }
            layer = video
        }
        guard let renderer = layer?.sampleBufferRenderer, renderer.status != .failed else { throw SharingError.render }
        guard renderer.isReadyForMoreMediaData else { return false }
        renderer.enqueue(buffer)
        audio?.start(at: buffer.presentationTimeStamp)
        return true
    }

    func dismiss() {
        onClose = nil
        blank()
        window.orderOut(nil)
        window.close()
    }
}

// Only the newest queued sample is retained while the main thread is busy.
final class CaptureSink: NSObject, SCStreamOutput, SCStreamDelegate {
    enum Event { case frame(CMSampleBuffer), audio([CMSampleBuffer]), unavailable(String) }
    private let lock = NSLock()
    private var pending: Event?
    private var pendingAudio: [CMSampleBuffer] = []
    private var finished = false
    private var dropped = 0
    private let deliver: @MainActor (Event, Int) -> Void

    init(deliver: @escaping @MainActor (Event, Int) -> Void) { self.deliver = deliver }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        send(.unavailable(error.localizedDescription))
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        if type == .audio {
            if sample.isValid, sample.numSamples > 0 { sendAudio(sample) }
            return
        }
        guard type == .screen, sample.isValid,
              let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, let status = SCFrameStatus(rawValue: raw) else {
            send(.unavailable("Invalid capture frame.")); return
        }
        switch status {
        case .idle, .started: return
        case .complete:
            guard sample.imageBuffer != nil else { send(.unavailable("No image available.")); return }
            send(.frame(sample))
        default: send(.unavailable(SharingError.source.rawValue))
        }
    }

    private func sendAudio(_ sample: CMSampleBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return }
        let schedule = pendingAudio.isEmpty
        if pendingAudio.count == 8 { pendingAudio.removeFirst() }
        pendingAudio.append(sample)
        if schedule {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.lock.lock()
                let samples = self.finished ? [] : self.pendingAudio
                self.pendingAudio.removeAll(keepingCapacity: true)
                self.lock.unlock()
                if !samples.isEmpty { self.deliver(.audio(samples), 0) }
            }
        }
    }

    private func send(_ event: Event) {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return }
        if case .unavailable = event { finished = true }
        let schedule = pending == nil
        if !schedule { dropped += 1 }
        pending = event
        if schedule {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.lock.lock()
                let item = self.pending
                let count = self.dropped
                self.pending = nil
                self.dropped = 0
                self.lock.unlock()
                if let item { self.deliver(item, count) }
            }
        }
    }
}
