import SwiftUI
import ScreenCaptureKit
import ServiceManagement

private struct Thumbnail: View {
    let source: Source
    @State private var picture: CGImage?
    var body: some View {
        ZStack {
            Color.black.opacity(0.85)
            if let picture {
                Image(decorative: picture, scale: 1).resizable().scaledToFit()
            } else {
                Image(systemName: "rectangle.dashed").foregroundStyle(.white)
            }
        }
        .task {
            let config = source.configuration(width: 360, fps: 1, cursor: false)
            let result = try? await SCScreenshotManager.captureImage(contentFilter: source.filter, configuration: config)
            if !Task.isCancelled { picture = result }
        }
    }
}

struct PickerPanel: View {
    @ObservedObject var session: Session
    let hide: () -> Void
    let connectTV: () -> Void
    let quit: () -> Void
    @State private var category = "Windows"
    @State private var settings = false
    @State private var crop: CGRect?
    @State private var login = SMAppService.mainApp.status == .enabled

    private var options: [Source] {
        session.sources.filter {
            switch $0.id {
            case .window: return category == "Windows"
            case .display: return category != "Windows" && $0.id.safe(for: session.target)
            }
        }
    }

    private var chosen: Source? {
        guard let source = session.chosen, options.contains(where: { $0.id == source.id }) else { return nil }
        if category != "Regions" { return source }
        guard case .display(let id, _) = source.id, let crop, crop.width >= 2, crop.height >= 2 else { return nil }
        return Source(id: .display(id, crop), title: "Region • " + source.title, filter: source.filter,
                      size: source.size, icon: source.icon)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("SomiCast", systemImage: "airplayvideo").font(.title2.bold())
                Spacer()
                Text(session.state.rawValue).foregroundStyle(session.running ? Color.red : Color.secondary)
                Button { settings.toggle() } label: { Image(systemName: settings ? "xmark" : "gearshape") }
                    .help(settings ? "Back to sharing" : "Settings")
                Button(action: quit) { Image(systemName: "power") }.help("Quit SomiCast")
            }
            if session.hasOutput { controls }
            if !session.message.isEmpty {
                Text(session.message).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            if settings { preferences } else { picker }
        }
        .padding(18)
        .frame(width: 506, height: 606, alignment: .topLeading)
        .onChange(of: category) { session.selected = nil; crop = nil }
        .onChange(of: session.selected) { crop = nil }
        .onChange(of: session.target) { session.selected = nil; crop = nil }
    }

    @ViewBuilder private var controls: some View {
        if session.state == .covered {
            Button("Dismiss black cover and reveal desktop") { session.closeOutput() }
        } else {
            HStack {
                Text(session.activeTitle).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button(session.running ? "Pause" : "Resume") { session.toggle() }
                Button("Stop", role: .destructive) { session.stop() }
            }
            if !session.stats.isEmpty {
                Text("Local renderer · " + session.stats).font(.caption).foregroundStyle(.secondary)
            }
            if session.running && session.shareAudio {
                Button(action: session.turnOffAudio) {
                    Label("Turn off shared audio", systemImage: "speaker.slash")
                }
            }
        }
    }

    @ViewBuilder private var picker: some View {
        HStack {
            Picker("Destination", selection: $session.target) {
                Text("Local preview").tag(nil as UInt32?)
                ForEach(session.destinations) { screen in
                    Text("\(screen.name) · \(screen.id)").tag(Optional(screen.id))
                }
            }.disabled(session.hasOutput)
            Button(action: connectTV) {
                Label("Connect TV…", systemImage: "airplayvideo")
            }.help("Open Displays settings to connect an AirPlay TV")
            Button {
                session.refreshDestinations()
                if CGPreflightScreenCaptureAccess() { Task { await session.refresh() } }
            } label: { Image(systemName: "arrow.clockwise") }
                .accessibilityLabel("Refresh destinations and thumbnails")
                .help("Refresh destinations and thumbnails")
        }
        Text(session.target == nil
             ? "In Displays settings, use Add Display to choose your TV and extend the desktop. Then select the TV here."
             : "Use a clean extended desktop. System overlays may appear. Check your Mac’s sound output.")
            .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
        Picker("Source", selection: $category) {
            ForEach(["Windows", "Displays", "Regions"], id: \.self) { Text($0) }
        }.labelsHidden().pickerStyle(.segmented)
        if category != "Windows" {
            Text("Everything visible in the selected area can be shared.").font(.caption).foregroundStyle(.orange)
        }
        if session.loading {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if session.sources.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "macwindow.on.rectangle").font(.largeTitle)
                Text("Choose content to share").font(.headline)
                Text("Screen Recording access is used for thumbnails and live video.").font(.callout)
                Button("Load sources") { Task { await session.refresh(request: true) } }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if category == "Regions", let source = session.chosen {
            HStack {
                Button("Back") { session.selected = nil }
                Text("Drag on the preview to choose a region.").font(.callout)
            }
            regionEditor(source)
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(options) { source in
                        Button { session.selected = source.id } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Thumbnail(source: source).id(session.pickerVersion).frame(height: 104).clipShape(RoundedRectangle(cornerRadius: 7))
                                HStack {
                                    if let icon = source.icon {
                                        Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                                    }
                                    Text(source.title).lineLimit(1).truncationMode(.middle)
                                }.font(.callout)
                            }.padding(5).contentShape(Rectangle())
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(session.selected == source.id ? Color.accentColor : .clear, lineWidth: 2))
                        }.buttonStyle(.plain).help(source.title)
                    }
                }.padding(3)
                if options.isEmpty { Text("No eligible sources in this category.") }
            }.frame(maxHeight: .infinity)
        }
        if !session.running { audioOptions }
        HStack {
            if session.running {
                Label(session.shareAudio ? "Sharing audio" : "Video only",
                      systemImage: session.shareAudio ? "speaker.wave.2" : "speaker.slash")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(session.running || session.state == .paused ? "Switch source" : "Start sharing") {
                if let chosen { session.start(chosen); if session.running { hide() } }
            }.buttonStyle(.borderedProminent).controlSize(.large).disabled(chosen == nil || !session.audioReady)
        }
    }

    private var audioOptions: some View {
        VStack(alignment: .leading, spacing: 5) {
            Toggle("Share audio", isOn: $session.shareAudio)
                .onChange(of: session.shareAudio) {
                    if session.shareAudio { session.refreshAudioOutputs() }
                }
            if session.shareAudio {
                HStack {
                    Picker("Audio output", selection: $session.audioDevice) {
                        Text(session.target == nil ? "Mac default output" : "Choose audio output").tag(nil as String?)
                        if let id = session.audioDevice, !session.audioOutputs.contains(where: { $0.id == id }) {
                            Text("Output unavailable").tag(Optional(id))
                        }
                        ForEach(session.audioOutputs) { device in
                            Text(device.name).tag(Optional(device.id))
                        }
                    }
                    Button("Sound Settings…") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                Text("Window sharing includes sound from the whole app. Display and region sharing include system audio.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func regionEditor(_ source: Source) -> some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / source.size.width, proxy.size.height / source.size.height)
            Thumbnail(source: source).id(session.pickerVersion)
                .frame(width: source.size.width * scale, height: source.size.height * scale)
                .overlay(alignment: .topLeading) {
                    if let crop {
                        Rectangle().strokeBorder(.white, lineWidth: 2).background(Color.accentColor.opacity(0.25))
                            .frame(width: crop.width * scale, height: crop.height * scale)
                            .offset(x: crop.minX * scale, y: crop.minY * scale)
                    }
                }
                .gesture(DragGesture(minimumDistance: 1).onChanged { value in
                    crop = Region.selection(from: value.startLocation, to: value.location, scale: scale, size: source.size)
                })
        }
    }

    private var preferences: some View {
        Form {
            Picker("Quality", selection: $session.quality) {
                ForEach(Quality.allCases, id: \.self) { q in Text(q.rawValue).tag(q) }
            }
            Toggle("Prefer 60 fps", isOn: $session.fps60)
            Toggle("Include pointer", isOn: $session.cursor)
            Toggle("Floating controls", isOn: $session.floating)
            Picker("Global shortcuts", selection: $session.hotkeys) {
                Text("Off").tag(0)
                Text("⌥⌘ + P / S / K").tag(1)
                Text("⌃⌘ + P / S / K").tag(2)
            }
            Text("P pauses or resumes, S stops, K opens the picker.").font(.caption)
            Toggle("Launch at login", isOn: Binding(get: { login }, set: { enabled in
                Task { @MainActor in
                    do {
                        if enabled { try SMAppService.mainApp.register() }
                        else { try await SMAppService.mainApp.unregister() }
                    } catch { session.message = error.localizedDescription }
                    login = SMAppService.mainApp.status == .enabled
                    if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
                }
            }))
            Text("Changes apply on the next start or resume. Video is capped at \(session.quality.width) px wide and \(session.fps60 ? 60 : session.quality.fps) fps. AirPlay controls transmission quality.")
                .font(.callout).foregroundStyle(.secondary)
        }.formStyle(.grouped)
    }
}
