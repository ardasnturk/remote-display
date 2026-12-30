#if os(macOS)
import Foundation
import CoreMedia
import VideoToolbox
import RemoteDisplayKit

/// H.264 in hardware, tuned for latency: no B-frames, low-latency rate control, real time.
final class VideoEncoder: @unchecked Sendable {
    let width: Int
    let height: Int
    private var session: VTCompressionSession?
    private let lock = NSLock()
    private let output: @Sendable (CMSampleBuffer) -> Void

    init(width: Int, height: Int, fps: Int, bitrate: Int, output: @escaping @Sendable (CMSampleBuffer) -> Void) throws {
        self.width = width
        self.height = height
        self.output = output
        let lowLatency: [CFString: Any] = [kVTVideoEncoderSpecification_EnableLowLatencyRateControl: true]
        var created: VTCompressionSession?
        var status = VTCompressionSessionCreate(
            allocator: nil, width: Int32(width), height: Int32(height), codecType: kCMVideoCodecType_H264,
            encoderSpecification: lowLatency as CFDictionary, imageBufferAttributes: nil, compressedDataAllocator: nil,
            outputCallback: nil, refcon: nil, compressionSessionOut: &created
        )
        if status != noErr {
            status = VTCompressionSessionCreate(
                allocator: nil, width: Int32(width), height: Int32(height), codecType: kCMVideoCodecType_H264,
                encoderSpecification: nil, imageBufferAttributes: nil, compressedDataAllocator: nil,
                outputCallback: nil, refcon: nil, compressionSessionOut: &created
            )
        }
        guard status == noErr, let created else {
            throw DisplayError(.captureFailed, "The video encoder could not start (\(status)).")
        }
        session = created
        let properties: [CFString: Any] = [
            kVTCompressionPropertyKey_RealTime: true,
            kVTCompressionPropertyKey_ProfileLevel: kVTProfileLevel_H264_High_AutoLevel,
            kVTCompressionPropertyKey_AllowFrameReordering: false,
            kVTCompressionPropertyKey_ExpectedFrameRate: fps,
            kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration: 20,
            kVTCompressionPropertyKey_MaxFrameDelayCount: 1,
            kVTCompressionPropertyKey_AverageBitRate: bitrate,
            kVTCompressionPropertyKey_MaximizePowerEfficiency: false,
        ]
        for (key, value) in properties {
            VTSessionSetProperty(created, key: key, value: value as CFTypeRef)
        }
        VTCompressionSessionPrepareToEncodeFrames(created)
    }

    deinit {
        if let session {
            VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
            VTCompressionSessionInvalidate(session)
        }
    }

    func setBitrate(_ bitrate: Int) {
        lock.withLock {
            guard let session else { return }
            VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate, value: bitrate as CFNumber)
        }
    }

    func encode(_ buffer: CVPixelBuffer, time: CMTime, keyframe: Bool) -> Bool {
        lock.withLock {
            guard let session else { return false }
            let options: CFDictionary? = keyframe ? [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary : nil
            let output = self.output
            let status = VTCompressionSessionEncodeFrame(session, imageBuffer: buffer, presentationTimeStamp: time, duration: .invalid,
                                            frameProperties: options, infoFlagsOut: nil) { status, _, sample in
                guard status == noErr, let sample else { return }
                output(sample)
            }
            return status == noErr
        }
    }
}
#endif
