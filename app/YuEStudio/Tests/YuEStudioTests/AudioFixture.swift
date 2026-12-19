import Foundation
import AVFoundation
import XCTest

/// Writes a short real FLAC from PCM samples so trim/export tests can decode and re-encode
/// without touching any real songs or Application Support data.
enum AudioFixture {
    static func writeTone(to url: URL, seconds: Double = 3, sampleRate: Double = 44_100) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let channels: AVAudioChannelCount = 2
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: channels) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatFLAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: Int(channels),
            AVLinearPCMBitDepthKey: 16,
        ]
        let frameCount = AVAudioFrameCount(sampleRate * seconds)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            throw CocoaError(.fileWriteUnknown)
        }
        buffer.frameLength = frameCount
        guard let data = buffer.floatChannelData else { throw CocoaError(.fileWriteUnknown) }
        for frame in 0..<Int(frameCount) {
            let sample = Float(sin(2 * Double.pi * 440 * Double(frame) / sampleRate) * 0.3)
            for channel in 0..<Int(channels) { data[channel][frame] = sample }
        }
        do {
            let file = try AVAudioFile(forWriting: url, settings: settings)
            try file.write(from: buffer)
        }
    }

    static func duration(of url: URL) throws -> Double {
        let file = try AVAudioFile(forReading: url)
        return Double(file.length) / file.processingFormat.sampleRate
    }
}
