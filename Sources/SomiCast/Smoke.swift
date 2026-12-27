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
        guard try preview.show(frame) else { throw SharingError.render }
        preview.blank()
    }
}
