import AppKit
import AVFoundation

@MainActor
enum Smoke {
    static func checkPreview() throws {
        let preview = try ExtendedDisplayOutput(target: nil)
        defer { preview.dismiss() }
        var pixels: CVPixelBuffer?
        let options = [kCVPixelBufferIOSurfacePropertiesKey: [:] as NSDictionary] as CFDictionary
        guard CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA, options, &pixels) == 0,
              let pixels else { throw SharingError.render }
        CVPixelBufferLockBaseAddress(pixels, [])
        memset(CVPixelBufferGetBaseAddress(pixels), 0xff, CVPixelBufferGetDataSize(pixels))
        CVPixelBufferUnlockBaseAddress(pixels, [])
        var format: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixels,
                formatDescriptionOut: &format) == noErr, let format else { throw SharingError.render }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 30),
            presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        var frame: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pixels,
                formatDescription: format, sampleTiming: &timing, sampleBufferOut: &frame) == noErr,
              let frame, try preview.show(frame) else { throw SharingError.render }
        preview.blank()
        preview.configureAudio(enabled: true, device: AudioOutput.available.first?.id)
        guard try preview.show(frame) else { throw SharingError.render }
        let silence = try silentAudio(at: frame.presentationTimeStamp)
        guard try preview.play(silence) else { throw SharingError.audio }
        preview.blank()
        guard try !preview.play(silence) else { throw SharingError.audio }
    }

    private static func silentAudio(at time: CMTime) throws -> CMSampleBuffer {
        let frames = 480
        let byteCount = frames * 4
        var description = AudioStreamBasicDescription(
            mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
            mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0)
        var format: CMAudioFormatDescription?
        var bytes: CMBlockBuffer?
        var sample: CMSampleBuffer?
        guard CMAudioFormatDescriptionCreate(allocator: nil, asbd: &description, layoutSize: 0,
                layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil,
                formatDescriptionOut: &format) == noErr, let format,
              CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil,
                blockLength: byteCount, blockAllocator: nil, customBlockSource: nil,
                offsetToData: 0, dataLength: byteCount, flags: kCMBlockBufferAssureMemoryNowFlag,
                blockBufferOut: &bytes) == noErr, let bytes,
              CMBlockBufferFillDataBytes(with: 0, blockBuffer: bytes, offsetIntoDestination: 0,
                dataLength: byteCount) == noErr,
              CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: bytes,
                formatDescription: format, sampleCount: frames, presentationTimeStamp: time,
                packetDescriptions: nil, sampleBufferOut: &sample) == noErr, let sample else {
            throw SharingError.audio
        }
        return sample
    }
}
