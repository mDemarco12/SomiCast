import AVFoundation
import CoreAudio

struct AudioOutput: Identifiable {
    let id: String
    let name: String

    static var available: [AudioOutput] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = property(kAudioHardwarePropertyDevices)
        var byteCount: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &byteCount) == noErr else { return [] }
        var devices = [AudioDeviceID](repeating: 0, count: Int(byteCount) / MemoryLayout<AudioDeviceID>.size)
        guard !devices.isEmpty else { return [] }
        let status = devices.withUnsafeMutableBytes { bytes in
            AudioObjectGetPropertyData(system, &address, 0, nil, &byteCount, bytes.baseAddress!)
        }
        guard status == noErr else { return [] }

        return devices.prefix(Int(byteCount) / MemoryLayout<AudioDeviceID>.size).compactMap { device in
            var streams = property(kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeOutput)
            var size: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(device, &streams, 0, nil, &size) == noErr, size > 0,
                  let uid = stringProperty(kAudioDevicePropertyDeviceUID, device: device),
                  let name = stringProperty(kAudioObjectPropertyName, device: device) else { return nil }
            return AudioOutput(id: uid, name: name)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func property(_ selector: AudioObjectPropertySelector,
                                 scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func stringProperty(_ selector: AudioObjectPropertySelector, device: AudioDeviceID) -> String? {
        var address = property(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue: value))
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}

@MainActor
final class SynchronizedAudio {
    private let renderer = AVSampleBufferAudioRenderer()
    private let clock = AVSampleBufferRenderSynchronizer()
    private var started = false

    init(device: String?, video: AVSampleBufferVideoRenderer) {
        renderer.audioOutputDeviceUniqueID = device
        clock.delaysRateChangeUntilHasSufficientMediaData = false
        clock.addRenderer(renderer)
        clock.addRenderer(video)
    }

    func start(at timestamp: CMTime) {
        guard !started, timestamp.isNumeric else { return }
        started = true
        let now = CMClockGetTime(CMClockGetHostTimeClock())
        let lead = CMTime(value: 120, timescale: 1000)
        clock.setRate(1, time: timestamp, atHostTime: now + lead)
    }

    func enqueue(_ sample: CMSampleBuffer) throws -> Bool {
        if renderer.status == .failed {
            throw renderer.error ?? SharingError.audio
        }
        guard started, renderer.isReadyForMoreMediaData,
              sample.presentationTimeStamp.isNumeric,
              !clock.currentTime().isNumeric || sample.presentationTimeStamp >= clock.currentTime() else { return false }
        renderer.enqueue(sample)
        return true
    }

    func stop() {
        renderer.isMuted = true
        clock.rate = 0
        renderer.flush()
    }
}
