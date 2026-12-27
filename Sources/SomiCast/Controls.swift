import SwiftUI
import Carbon.HIToolbox

@MainActor
final class Shortcuts {
    private var registrations: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private let invoke: (UInt32) -> Void
    private static let signature: UInt32 = 0x534F4D49

    init(invoke: @escaping (UInt32) -> Void) {
        self.invoke = invoke
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard result == noErr, key.signature == 0x534F4D49 else { return OSStatus(eventNotHandledErr) }
            let shortcuts = Unmanaged<Shortcuts>.fromOpaque(context).takeUnretainedValue()
            let id = key.id
            DispatchQueue.main.async { shortcuts.invoke(id) }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func configure(_ mode: Int) -> Bool {
        registrations.forEach { UnregisterEventHotKey($0) }
        registrations = []
        guard mode > 0 else { return true }
        guard handler != nil else { return false }
        let mods = UInt32(cmdKey | (mode == 1 ? optionKey : controlKey))
        for (index, code) in [kVK_ANSI_P, kVK_ANSI_S, kVK_ANSI_K].enumerated() {
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(UInt32(code), mods, EventHotKeyID(signature: Self.signature, id: UInt32(index)),
                                             GetApplicationEventTarget(), 0, &ref)
            guard status == noErr, let ref else {
                _ = configure(0)
                return false
            }
            registrations.append(ref)
        }
        return true
    }
}

struct FloatingControls: View {
    @ObservedObject var session: Session
    let switchSource: () -> Void
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "circle.grid.2x2.fill").foregroundStyle(.secondary)
            Button(action: session.toggle) {
                Label(session.running ? "Pause" : "Resume", systemImage: session.running ? "pause.fill" : "play.fill")
            }
            Button(action: switchSource) { Label("Switch", systemImage: "arrow.triangle.2.circlepath") }
            Button(action: session.stop) { Label("Stop", systemImage: "stop.fill").foregroundStyle(.red) }
        }.padding(12)
    }
}
