import SwiftUI

@main
@MainActor
final class SomiCastApp: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = SomiCastApp()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    private let session = Session()
    private let panel = NSPopover()
    private var controls: NSPanel?
    private lazy var keys = Shortcuts { [weak self] id in
        guard let self else { return }
        switch id {
        case 0: self.session.toggle()
        case 1: if self.session.running || self.session.state == .paused { self.session.stop() }
        default: self.toggle()
        }
    }

    private func configureKeys() {
        if !keys.configure(session.hotkeys) {
            session.hotkeys = 0
            session.message = "Shortcut unavailable. Choose a different combination."
        }
    }

    private var item: NSStatusItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        session.statusChanged = { [weak self] in self?.update() }
        update()
        if CommandLine.arguments.contains("--smoke-test") {
            print("Status item installed. Screens: \(Displays.all.count), eligible: \(session.destinations.count)")
            print("Capture access already granted: \(CGPreflightScreenCaptureAccess())")
            do {
                try Smoke.checkPreview()
                print("Synthetic frame enqueued before and after blanking. Preview dismissed.")
            } catch { fatalError(error.localizedDescription) }
            NSApp.terminate(nil)
            return
        }
        session.shortcutsChanged = { [weak self] in self?.configureKeys() }
        configureKeys()
        panel.behavior = .transient
        panel.delegate = self
        panel.contentViewController = NSHostingController(rootView: PickerPanel(session: session,
            hide: { [weak self] in self?.panel.performClose(nil) },
            connectTV: { [weak self] in self?.connectTV() },
            quit: { NSApp.terminate(nil) }))
        NotificationCenter.default.addObserver(self, selector: #selector(layoutChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(sleep),
            name: NSWorkspace.willSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(sleep),
            name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
    }

    private func update() {
        if session.floating && (session.running || session.state == .paused) {
            if controls == nil {
                let bar = NSPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
                                  backing: .buffered, defer: false)
                bar.titleVisibility = .hidden
                bar.titlebarAppearsTransparent = true
                bar.isMovableByWindowBackground = true
                bar.hidesOnDeactivate = false
                bar.level = .floating
                bar.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
                let view = NSHostingView(rootView: FloatingControls(session: session, switchSource: { [weak self] in self?.toggle() }))
                bar.contentView = view
                bar.setContentSize(view.fittingSize)
                if let frame = NSScreen.screens.first?.visibleFrame {
                    bar.setFrameOrigin(NSPoint(x: frame.midX - bar.frame.width / 2, y: frame.maxY - bar.frame.height - 14))
                }
                controls = bar
            }
            controls?.orderFrontRegardless()
        } else { controls?.orderOut(nil) }
        let symbol = session.running ? "record.circle.fill" : session.state == .paused ? "pause.circle" : "airplayvideo"
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "SomiCast " + session.state.rawValue)
        item.button?.contentTintColor = session.running ? .systemRed : nil
        item.button?.toolTip = "SomiCast · " + session.state.rawValue
    }

    @objc private func toggle() {
        guard let button = item.button else { return }
        if panel.isShown { panel.performClose(nil); return }
        session.refreshDestinations()
        panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        if CGPreflightScreenCaptureAccess() { Task { await session.refresh() } }
    }

    private func connectTV() {
        let displaysSettings = "x-apple.systempreferences:com.apple.Displays-Settings.extension"
        guard let url = URL(string: displaysSettings), NSWorkspace.shared.open(url) else {
            session.message = "Open Control Center → Screen Mirroring, choose your TV, then extend the display."
            return
        }
        panel.performClose(nil)
    }

    func popoverDidClose(_ notification: Notification) { session.clearPicker() }
    @objc private func layoutChanged() {
        session.displaysChanged()
        if panel.isShown, CGPreflightScreenCaptureAccess() { Task { await session.refresh() } }
    }
    @objc private func sleep() { if session.running { session.pause("Session suspended.") } }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if session.hasOutput && session.target != nil {
            session.stop()
            let alert = NSAlert()
            alert.messageText = "Quitting will reveal the extended desktop"
            alert.informativeText = "Disconnect AirPlay first to keep the desktop private."
            alert.addButton(withTitle: "Keep covered")
            alert.addButton(withTitle: "Quit")
            if alert.runModal() == .alertFirstButtonReturn { return .terminateCancel }
        }
        session.closeOutput()
        return .terminateNow
    }
}
